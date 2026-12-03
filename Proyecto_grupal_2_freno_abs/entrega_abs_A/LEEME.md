# Subgrupo A — primera entrega de desarrollo

Alcance confirmado: calibración, firmware de pruebas/PID, registro CSV, medición de la planta y documentación del banco. Esta entrega parte del último código pegado en la conversación (PWM 255 y prueba r), no modifica el repositorio remoto.

## Contenido y estado
- `abs_A/abs_A.ino`: abrir en Arduino IDE. ESP32 con core 3.x. Conserva los pines indicados por el usuario. Canales PWM explícitos 0 y 2.
- `matlab/capturar_abs.m`: captura, configuración y dos gráficas; genera CSV y archivo serial con parámetros/eventos.
- `ejemplo_csv_SINTETICO.csv`: exclusivamente ejemplo de formato; NO son mediciones ni resultados para el informe.
- `documentacion/bitacora.csv`: plantilla de registro de corridas.
- `documentacion/montaje.md`: conexiones previstas y lista de información por completar.
- `documentacion/PID_provisional.md`: ecuación, unidades, límites y decisiones pendientes.

La lógica fue probada en C++ con entradas/salidas simuladas. No se compiló para ESP32 ni se ejecutó MATLAB o hardware en este entorno. No se conocen todavía ganancias correctas, recorrido útil, modelo validado ni velocidades iniciales reproducibles. El PID es una implementación provisional propia; falta compararlo con el código de la tarea que el equipo debe aportar.

## Paso 1. Preparar y verificar la carga
1. Guardar copia del sketch que funciona. Abrir `abs_A/abs_A.ino` y seleccionar la misma placa ESP32 y puerto que ya funcionan.
2. Verificar el cableado con `montaje.md`; cargar el sketch.
3. Abrir Monitor Serie a 115200 baudios y seleccionar **Nueva línea**. Todos los comandos se envían con Enter. No basta escribir un carácter sin enviarlo.
4. Enviar `cfg`: comprobar PWM=255, muestreo=100 ms y calibrado=0. No hay parámetros persistentes: se pierden al reiniciar o al abrir un puerto que reinicie la placa.
5. Enviar `r`: abre freno, espera 1 s y activa motor. Enviar `r` nuevamente: apaga y deja abierto. `x` cancela cualquier modo y libera el freno. Los comandos b/m/f/p se aceptan solo en reposo. `r` no reemplaza un paro universal: usar `x` en los demás modos.
6. Tomar captura del Monitor Serie con INICIO, MOTOR_ON, RPM y FIN. Anotar versión del core y placa usada.

## Paso 2. Calibrar el freno
1. Mantener motor apagado. `a 180` solicita la posición abierta original. Verificar físicamente que realmente queda libre. No confundir ángulo solicitado con fuerza o posición medida.
2. Mover con `a ANGULO` en pasos pequeños de 2–5 grados hacia el contacto. No probar directamente el extremo 0 sin verificar recorrido. Con el disco detenido, comprobar el roce girándolo suavemente a mano; retirar las manos antes de cualquier prueba motorizada.
3. Anotar A=abierto y C=primer contacto. El sentido puede ser decreciente o creciente; el firmware admite ambos.
4. Determinar gradualmente M=máxima actuación útil, sin forzar servo ni mecanismos. Al principio usar un límite conservador y revisarlo mediante ensayos progresivos.
5. Enviar `lim A C M` sustituyendo letras por valores medidos; debe cumplirse que C esté entre A y M y A sea distinto de M. La orden confirma calibración, abre el freno y fija inicialmente la prueba b en C.
6. Seleccionar posiciones intermedias con `fijo ANGULO`. `f` aplica esa posición durante 1 s con motor apagado y después abre. `b` la aplica durante el ensayo rotatorio.
7. Tomar fotos del freno abierto, primer contacto y máximo útil. Completar una tabla ángulo/pulso/contacto/respuesta. El firmware acepta a 0..180 para calibración manual: ese rango NO garantiza que todo el recorrido sea seguro para su mecanismo.

## Paso 3. Capturar un ensayo de giro libre
1. Cerrar Monitor Serie antes de abrir MATLAB; un solo programa usa el puerto.
2. Agregar la carpeta matlab al path. Ejemplo para m, cambiando COM3 por el puerto real:

```matlab
archivo = capturar_abs("COM3", "m", ["ts 100", "tm 8000", "reg 12000"], "datos", 30);
```

3. Guardar CSV, archivo `_serial.txt` y gráfica. Capturar la figura de velocidad y anotar si la rueda se detuvo antes de FIN. Aumentar `reg` si hace falta.
4. La muestra de 100 ms es provisional: con 36 pulsos/vuelta, un pulso equivale a 16.67 RPM. 500 ms mejora resolución a 3.33 RPM, pero pierde detalle temporal. No justificar la frecuencia únicamente por tener más muestras; revisar ruido, duración y retardo. `ts 50..500` permite comparar después.

## Paso 4. Capturar frenado fijo con órdenes conocidas
Definir A,C,M,F con sus mediciones reales en MATLAB. No ejecutar el siguiente bloque sin sustituir esas variables.

```matlab
config = [compose("lim %d %d %d",A,C,M), compose("fijo %d",F), ...
          "ts 100", "tm 8000", "reg 12000", "delay 0", "rampa 4"];
archivo = capturar_abs("COM3", "b", config, "datos", 30);
```

`delay` es una demora programada en ms entre apagar el motor y enviar la orden al freno. No representa el retardo mecánico del servo. Aunque sea cero, se registran eventos separados MOTOR_OFF y APLICACION_FRENO. La orden se procesa en la siguiente vuelta del loop; el tiempo real aparece en el CSV. Para p se registra HABILITACION_PID y cada actualización como CONTROL. No se mide el instante físico de contacto.

Probar al menos tres posiciones progresivas entre contacto y máximo útil y comprobar que la respuesta cambia. Intercalar giro libre m para vigilar cambios de rozamiento. Elegir condiciones suaves primero. Reservar una corrida nueva de cada región de interés para validación; no usarla al ajustar el modelo.

## Paso 5. Conseguir dos condiciones iniciales repetibles
- PWM 255 ya arranca; no volver a suponer que PWM 160 lo hará. `tm MS` permite variar la duración de aceleración a PWM completo para explorar dos velocidades iniciales. `pwm VALOR` existe, pero requiere validar el arranque otra vez.
- Este firmware NO regula automáticamente la velocidad de arranque: acelera por tiempo. Comparar la última velocidad medida antes de MOTOR_OFF en todas las corridas, aceptar solo las que estén dentro de una tolerancia definida por el equipo según ruido y repetibilidad.
- Los tiempos nominales no garantizan velocidades iguales. Si no se obtienen dos condiciones repetibles con este método, habrá que agregar disparo por velocidad o control de arranque antes de la campaña final.
- Como campaña inicial sugerida (no requisito textual adicional): 2 velocidades × (m + 3 posiciones fijas) × 3 repeticiones = 24 corridas. Para una revisión rápida pueden comenzar con m y una posición, y ampliar después. Esto es identificación, no sustituye las 12 comparaciones finales fijo/PID.
- Registrar ensayo, configuración, velocidad inicial medida, temperatura/roce observado y clasificación ajuste/validación. Capturar la superposición de repeticiones.

## Paso 6. Entregar datos para modelo y preparar PID
Entregar al resto del equipo CSV, serial de parámetros, bitácora, posiciones calibradas y fotos. Solicitar modelo local orden-servo -> velocidad/desaceleración, límites de validez y ganancias iniciales justificadas. El modelo torque -> velocidad por sí solo no identifica la ganancia del servo.

El comando `pid KP KI KD` configura ganancias no negativas; `p` inicia el ensayo cerrado, con el mismo arranque que m/b. Antes de usarlo debe confirmarse `lim`. Todas las ganancias inician en cero y p queda bloqueado en ese caso. No hay ganancias de ejemplo recomendadas: deben proceder del modelo. La trayectoria baja linealmente desde la velocidad medida al apagar motor a cero en `rampa SEG`.

La misma referencia queda registrada en m/b para comparación. En r/f no corresponde referencia (NaN). Elegir `reg` mayor que la rampa más un margen, y `delay 0` inicialmente. Una rampa demasiado lenta puede ser imposible de seguir si el giro libre ya desacelera más rápido; demasiado rápida puede exceder el freno máximo. Validar con la envolvente experimental m/b.

## Paso 7. Git y documentación
Copiar esta entrega dentro de `Proyecto_grupal_2_freno_abs` en una rama de trabajo acordada por el equipo, conservando la versión previa. Separar commits para firmware, captura y mediciones reales. No presentar el ejemplo sintético como ensayo. Completar montaje/materiales y conservar evidencias de protección/fijación. La contribución A termina con una base probada en hardware, datos trazables y firmware PID listo para integrar; las ganancias finales y el análisis dependen del modelo y de las pruebas físicas.

## CSV
Las muestras son promedios de velocidad de la ventana que termina en t_s. servo_deg/servo_us son la orden vigente al emitir la fila, no una medida física. Para identificación, reconstruir entradas por eventos y considerar ventanas que cruzan cambios. `u_norm` va de 0 (abierto) a 1 (máximo calibrado), sin afirmar proporcionalidad con fuerza. error_rad_s=omega-ref (signo elegido para freno unilateral). Eventos llevan velocidad NaN; usar filas tipo=muestra para calcular métricas. Los parámetros quedan en el archivo serial complementario. La captura envía x al terminar, fallar o agotarse el tiempo; una desconexión física no garantiza que x llegue y r no tiene timeout automático.
