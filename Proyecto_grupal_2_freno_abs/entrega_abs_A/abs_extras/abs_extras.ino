#include <Arduino.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

// ESP32 Arduino core 3.x. Pines y pulsos conservados del montaje del usuario.
const int SERVO_PIN=18, MOTOR_PWM=17, MOTOR_IN1=16, MOTOR_IN2=15, SENSOR_PIN=4;
const int RANURAS=36, PULSO_MIN=700, PULSO_MAX=2300;
portMUX_TYPE mux=portMUX_INITIALIZER_UNLOCKED;
volatile uint32_t pulsos=0;
enum Estado { ESPERA, ABRIENDO, ACELERANDO, FRENANDO, SOLO_SERVO };
Estado estado=ESPERA;
char modo='-';
bool listo=false, calibrado=false;
int abierto=180, contacto=180, maxFreno=0, fijo=0, angulo=180, pwm=255, pwmAplicado=0;
unsigned long Ts=100, tiempoMotor=8000, registro=8000, demora=0;
unsigned long inicio=0, cambio=0, ultima=0, apagado=0, ultimoControl=0;
bool aplicado=false;
float kp=0,ki=0,kd=0,rampa=4.0f,tauD=0.15f;
float integral=0,derivada=0,omegaAnterior=0,omegaInicial=0,omega=0;
float referencia=NAN,errorControl=NAN,u=0;
// 0: PI base, 1: prueba de recuperación con apertura programada, 2: detector externo.
int extraModo = 0;
unsigned long inicioPulso_ms = 3500, duracionPulso_ms = 1200;
float esfuerzoPulso = 0.0f;
const int ANGULO_MAX_PULSO = 110;
float umbralDecel = 5.0f;  // rad/s². Valor inicial para el piloto.
unsigned long ventanaDecel_ms = 600, liberar_ms = 600;

enum EstadoPulso { PENDIENTE, ACTIVO, FINALIZADO };
EstadoPulso pulsoExtra = PENDIENTE;
bool liberando = false;
unsigned long inicioPulsoReal = 0, inicioLiberacion = 0, inicioVentana = 0;
float omegaVentana = 0;

char linea[100]; size_t nLinea=0; bool overflow=false;

void IRAM_ATTR contarPulso(){ portENTER_CRITICAL_ISR(&mux); ++pulsos; portEXIT_CRITICAL_ISR(&mux); }
uint32_t tomarPulsos(){ portENTER_CRITICAL(&mux); uint32_t n=pulsos;pulsos=0;portEXIT_CRITICAL(&mux);return n; }
int pulsoServo(){return (int)map(angulo,0,180,PULSO_MIN,PULSO_MAX);}
void servo(int a){angulo=constrain(a,0,180);ledcWrite(SERVO_PIN,(pulsoServo()*16384UL)/20000UL);}
void motor(int valor){pwmAplicado=valor;digitalWrite(MOTOR_IN1,valor?HIGH:LOW);digitalWrite(MOTOR_IN2,LOW);ledcWrite(MOTOR_PWM,valor);}
const char* nombre(){switch(estado){case ESPERA:return "ESPERA";case ABRIENDO:return "ABRIENDO";case ACELERANDO:return "MOTOR_ON";case FRENANDO:return "FRENANDO";case SOLO_SERVO:return "SOLO_SERVO";}return "?";}
void fila(unsigned long t,const char* tipo,uint32_t pulsosM,float rpm,const char* detalle){
  Serial.printf("%.3f,%s,%c,%s,%lu,%.3f,%.5f,%.5f,%.5f,%d,%d,%d,%.5f,%s\n",
    (t-inicio)/1000.0,tipo,modo,nombre(),(unsigned long)pulsosM,rpm,
    !strcmp(tipo,"muestra")?omega:NAN,referencia,errorControl,angulo,pulsoServo(),pwmAplicado,u,detalle);
}
void evento(unsigned long t,const char* texto){fila(t,"evento",0,NAN,texto);}
void config(){
  Serial.printf("#extra,escenario=%d,pulso_ms=%lu,duracion_ms=%lu,pulso_u=%.3f,"
                "umbral_rad_s2=%.3f,ventana_ms=%lu,liberar_ms=%lu\n",
                extraModo,inicioPulso_ms,duracionPulso_ms,esfuerzoPulso,
                umbralDecel,ventanaDecel_ms,liberar_ms);
  Serial.printf("#config,Ts_ms=%lu,pwm=%d,motor_ms=%lu,registro_ms=%lu,demora_ms=%lu,abierto=%d,contacto=%d,max=%d,fijo=%d,calibrado=%d,kp=%.6f,ki=%.6f,kd=%.6f,rampa_s=%.3f,tauD_s=%.3f\n",Ts,pwm,tiempoMotor,registro,demora,abierto,contacto,maxFreno,fijo,calibrado,kp,ki,kd,rampa,tauD);}
void menu(){Serial.println("# b=freno fijo; m=libre; r=continuo/toggle; f=servo; p=PID; x=parar; h=ayuda. Comandos con salto de linea.");}
void terminar(unsigned long t){motor(0);servo(abierto);u=0;evento(t,"FIN");estado=ESPERA;modo='-';menu();}
void iniciar(char c){
  if((c=='b'||c=='f'||c=='p')&&!calibrado){Serial.println("#ERROR: calibrar con a y confirmar lim ABIERTO CONTACTO MAX antes de frenar");return;}
  if(c=='p' && kp+ki+kd<=0){Serial.println("#ERROR: configurar ganancias PID no nulas");return;}
  if((c=='b'||c=='f')&&(fijo<min(abierto,maxFreno)||fijo>max(abierto,maxFreno))){Serial.println("#ERROR: fijo fuera de limites calibrados");return;}
  if (c == 'p' && extraModo == 1 &&
      (inicioPulso_ms < demora || duracionPulso_ms < Ts ||
       inicioPulso_ms + duracionPulso_ms + 2 * Ts >= registro ||
       inicioPulso_ms + duracionPulso_ms + Ts >= rampa * 1000.0f)) {
    Serial.println("#ERROR: el pulso debe caber en la rampa y dejar tiempo de recuperacion");
    return;
  }
  motor(0);servo(abierto);tomarPulsos();modo=c;estado=ABRIENDO;
  pulsoExtra = PENDIENTE;
  liberando = false;
  inicio=cambio=ultima=millis();aplicado=false;integral=derivada=omega=0;
  referencia=errorControl=NAN;u=0;config();
  Serial.println("t_s,tipo,modo,estado,pulsos,rpm,omega_rad_s,ref_rad_s,error_rad_s,servo_deg,servo_us,motor_pwm,u_norm,evento");
  evento(inicio,"INICIO");
}
void aplicarPID(unsigned long ahora){
  float dt=(ahora-ultimoControl)/1000.0f; if(dt<=0)return;
  ultimoControl=ahora;
  float t=(ahora-apagado)/1000.0f;
  referencia=omegaInicial*max(0.0f,1.0f-t/rampa);
  errorControl=omega-referencia; // Velocidad excesiva => mas freno.
  float d=(omega-omegaAnterior)/dt;omegaAnterior=omega;
  float alpha=dt/(tauD+dt);derivada+=alpha*(d-derivada);
  const char* eventoPulso = nullptr;
  const char* eventoAntibloqueo = nullptr;
  bool aplicarPulso = false;
  if (extraModo != 0) {
    const bool liberarAntes = liberando;
    if (extraModo == 1 && pulsoExtra == PENDIENTE && ahora - apagado >= inicioPulso_ms) {
      if (omega >= 8.0f && referencia > 0.0f) {
        pulsoExtra = ACTIVO;
        inicioPulsoReal = ahora;
        eventoPulso = "PERTURBACION_INICIO";
      } else {
        pulsoExtra = FINALIZADO;
        eventoPulso = "PERTURBACION_OMITIDA";
      }
    }
    if (extraModo == 1 && pulsoExtra == ACTIVO && ahora - inicioPulsoReal >= duracionPulso_ms) {
      pulsoExtra = FINALIZADO;
      eventoPulso = "PERTURBACION_FIN";
    }

    if (extraModo == 2) {
      if (liberando && ahora - inicioLiberacion >= liberar_ms) {
        liberando = false;
        inicioVentana = ahora;
        omegaVentana = omega;
        eventoAntibloqueo = "ANTIBLOQUEO_RETORNO";
      }

      // Comparar sobre una ventana de varias muestras para reducir el efecto
      // de un pulso aislado. u es la orden aplicada en la muestra anterior.
      const unsigned long ventanaReal = ahora - inicioVentana;
      if (!liberando && ventanaReal >= ventanaDecel_ms) {
        const float decel = 1000.0f * (omegaVentana - omega) / ventanaReal;
        const float ordenContacto = float(contacto - abierto) / (maxFreno - abierto);
        const bool evaluable = referencia > 0.0f && omegaVentana >= 8.0f && u > ordenContacto;
        Serial.printf("#detector,t_s=%.3f,decel_rad_s2=%.3f,evaluable=%d\n",
                      (ahora - inicio) / 1000.0, decel, evaluable);
        if (evaluable && decel > umbralDecel) {
          liberando = true;
          inicioLiberacion = ahora;
          eventoAntibloqueo = "ANTIBLOQUEO_LIBERA";
          Serial.printf("#antibloqueo,t_s=%.3f,decel_rad_s2=%.3f,ventana_ms=%lu\n",
                        (ahora - inicio) / 1000.0, decel, ventanaReal);
        }
        inicioVentana = ahora;
        omegaVentana = omega;
      }
    }
    aplicarPulso = extraModo == 1 && pulsoExtra == ACTIVO;
    // El integral queda congelado durante una sustitución de la orden.
    // Al retomar el PI, la derivada se sigue calculando con muestras recientes.
    if (liberando || aplicarPulso) {
      const int orden = liberando ? abierto : (int)lroundf(
        abierto + esfuerzoPulso * (ANGULO_MAX_PULSO - abierto));

  // u_norm conserva su rango de 0 a 1. servo_deg registra el ángulo real ordenado.
      u = constrain(float(orden - abierto) / (maxFreno - abierto), 0.0f, 1.0f);
      servo(orden);
      if (eventoPulso) evento(ahora, eventoPulso);
      if (eventoAntibloqueo) evento(ahora, eventoAntibloqueo);
      return;
    }
    if (liberarAntes && !liberando) derivada = 0.0f;
  }

  float candidato=integral+ki*errorControl*dt;
  float bruto=kp*errorControl+candidato+kd*derivada;
  // Integracion condicional: no acumular hacia una saturacion.
  if((bruto>=0&&bruto<=1)||(bruto>1&&errorControl<0)||(bruto<0&&errorControl>0))integral=candidato;
  u=constrain(kp*errorControl+integral+kd*derivada,0.0f,1.0f);
  servo((int)lroundf(abierto+u*(maxFreno-abierto)));
  if (eventoPulso) evento(ahora, eventoPulso);
  if (eventoAntibloqueo) evento(ahora, eventoAntibloqueo);
}
void comando(char* s){
  if(!strcmp(s,"x")){if(estado!=ESPERA)terminar(millis());else{motor(0);servo(abierto);}return;}
  if(!strcmp(s,"r")&&modo=='r'){terminar(millis());return;}
  if(estado!=ESPERA){Serial.println("#ERROR: ensayo activo; usar x para terminar");return;}
  if(strlen(s)==1 && strchr("bmrfp",s[0])){iniciar(s[0]);return;}
  char key[20],extra;float a,b,c;int count=sscanf(s,"%19s %f %f %f %c",key,&a,&b,&c,&extra);
  bool ok=false;
  if(count==2&&isfinite(a)&&fabsf(a)<=1000000){
    int v=(int)a;
    if(!strcmp(key,"extra")&&a==v&&v>=0&&v<=2){extraModo=v;ok=true;}
    if(!strcmp(key,"a")&&a==v&&v>=0&&v<=180){servo(v);ok=true;}
    if(!strcmp(key,"fijo")&&a==v&&v>=0&&v<=180){fijo=v;ok=true;}
    if(!strcmp(key,"pwm")&&a==v&&v>=0&&v<=255){pwm=v;ok=true;}
    if(!strcmp(key,"ts")&&a==v&&v>=50&&v<=500){Ts=v;ok=true;}
    if(!strcmp(key,"tm")&&a==v&&v>=500&&v<=30000){tiempoMotor=v;ok=true;}
    if(!strcmp(key,"reg")&&a==v&&v>=1000&&v<=60000){registro=v;ok=true;}
    if(!strcmp(key,"delay")&&a==v&&v>=0&&v<=5000){demora=v;ok=true;}
    if(!strcmp(key,"rampa")&&a>=0.5f&&a<=60){rampa=a;ok=true;}
    if(!strcmp(key,"tau")&&a>=0.01f&&a<=5){tauD=a;ok=true;}
  }
  if(count==4&&isfinite(a)&&isfinite(b)&&isfinite(c)){
    if (!strcmp(key,"pulso") && a>=500 && a<=20000 && b>=400 && b<=2000 &&
        a==(int)a && b==(int)b && c>=0 && c<=1) {
      inicioPulso_ms=a; duracionPulso_ms=b; esfuerzoPulso=c; ok=true;
    }
    if (!strcmp(key,"detector") && a>0 && a<=60 && b>=200 && b<=1500 &&
        c>=200 && c<=2000 && b==(int)b && c==(int)c) {
      umbralDecel=a; ventanaDecel_ms=b; liberar_ms=c; ok=true;
    }
    if(!strcmp(key,"lim")&&a>=0&&a<=180&&b>=0&&b<=180&&c>=0&&c<=180&&a==(int)a&&b==(int)b&&c==(int)c&&a!=c&&b>=min(a,c)&&b<=max(a,c)){
      abierto=a;contacto=b;maxFreno=c;fijo=contacto;calibrado=true;servo(abierto);ok=true;
    }
    if(!strcmp(key,"pid")&&a>=0&&b>=0&&c>=0&&a<=100&&b<=100&&c<=100){kp=a;ki=b;kd=c;ok=true;}
  }
  if(!strcmp(s,"h")){menu();Serial.println("# a GRADOS; lim ABIERTO CONTACTO MAX; fijo GRADOS; pwm 0..255; ts 50..500; tm MS; reg MS; delay MS; pid KP KI KD; rampa SEG; tau SEG; cfg");
    Serial.println("# extra 0..2; pulso INICIO_MS DURACION_MS U; detector UMBRAL VENTANA_MS LIBERAR_MS");
    return;}
  if(!strcmp(s,"cfg")){config();return;}
  if(ok){Serial.println("#OK");config();}else Serial.println("#ERROR: comando o rango invalido; usar h");
}
void setup(){
  Serial.begin(115200);pinMode(MOTOR_IN1,OUTPUT);pinMode(MOTOR_IN2,OUTPUT);
  digitalWrite(MOTOR_IN1,LOW);digitalWrite(MOTOR_IN2,LOW);
  if(!ledcAttachChannel(MOTOR_PWM,20000,8,0)){Serial.println("#ERROR PWM motor");return;}motor(0);
  if(!ledcAttachChannel(SERVO_PIN,50,14,2)){Serial.println("#ERROR PWM servo");return;}
  pinMode(SENSOR_PIN,INPUT);attachInterrupt(digitalPinToInterrupt(SENSOR_PIN),contarPulso,FALLING);
  servo(abierto);listo=true;menu();
}
void loop(){
  if(!listo)return;
  // Una linea por comando. x/r funcionan durante el ensayo; sin bloqueos.
  while(Serial.available()){
    char ch=Serial.read();if(ch=='\r'||ch=='\n'){
      if(overflow)Serial.println("#ERROR linea demasiado larga");
      else if(nLinea){linea[nLinea]=0;comando(linea);}
      nLinea=0;overflow=false;
    }else if(!overflow){if(nLinea<sizeof(linea)-1)linea[nLinea++]=ch;else overflow=true;}
  }
  if(estado==ESPERA)return;
  unsigned long ahora=millis(),dt=ahora-ultima;bool muestra=dt>=Ts;
  uint32_t n=0;float rpm=NAN;
  if(muestra){n=tomarPulsos();ultima=ahora;rpm=n*60000.0f/(RANURAS*dt);omega=rpm*2*PI/60;}
  if(estado==FRENANDO){
    if(!aplicado&&ahora-apagado>=demora){
      aplicado=true;
      if(modo=='b'){servo(fijo);u=(float)(fijo-abierto)/(maxFreno-abierto);}
      evento(ahora,modo=='p'?"HABILITACION_PID":"APLICACION_FRENO"); // Eventos de orden; no prueban contacto mecanico.
    }
    if(muestra){
      referencia=omegaInicial*max(0.0f,1.0f-(ahora-apagado)/1000.0f/rampa);errorControl=omega-referencia;
      if(modo=='p'&&aplicado){aplicarPID(ahora);evento(ahora,"CONTROL");}
    }
  }
  // La velocidad es promedio de la ventana anterior; la orden es la vigente al emitir.
  if(muestra)fila(ahora,"muestra",n,rpm,"");
  if(estado==ABRIENDO&&ahora-cambio>=1000){
    cambio=ahora;
    if(modo=='f'){servo(fijo);estado=SOLO_SERVO;evento(ahora,"APLICACION_FRENO");}
    else{motor(pwm);estado=ACELERANDO;evento(ahora,"MOTOR_ON");}
  }else if(estado==ACELERANDO&&modo!='r'&&ahora-cambio>=tiempoMotor&&muestra){
    motor(0);apagado=cambio=ultimoControl=ahora;omegaInicial=omegaAnterior=omega;
    inicioVentana = ahora;
    omegaVentana = omega;
    estado=FRENANDO;referencia=omegaInicial;errorControl=0;evento(ahora,"MOTOR_OFF");
    // m nunca aplica freno. b/p lo habilitan tras demora; quedan eventos distintos.
    aplicado=(modo=='m');
  }else if(estado==FRENANDO&&ahora-apagado>=registro){terminar(ahora);}
  else if(estado==SOLO_SERVO&&ahora-cambio>=1000){terminar(ahora);}
}
