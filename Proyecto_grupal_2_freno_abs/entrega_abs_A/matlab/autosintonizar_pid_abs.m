%% Rangos de búsqueda y configuración del banco
% MATLAB prueba el producto cartesiano de estos vectores.
rango_Kp = [0.25 0.35];
rango_Ki = [0.04 0.08];
rango_Kd = [0 0.02];
ganancias_base = [0.30 0.06 0];

puerto = "COM8";
muestreo_ms = 100;
aceleracion_ms = 8000;
registro_ms = 13000;
rampa_s = 10;
tolerancia_inicial_rad_s = 2;

%% Ejecutar la búsqueda y validar con una corrida nueva
assert(exist('capturar_abs','file') == 2, ...
    'Poné capturar_abs.m junto a este script, o agregalo a la ruta de MATLAB.');
assert(~isempty(rango_Kp) && ~isempty(rango_Ki) && ~isempty(rango_Kd), ...
    'Cada rango debe contener al menos un valor.');
assert(1000*rampa_s+muestreo_ms <= registro_ms, ...
    'El registro debe cubrir toda la rampa y al menos una muestra adicional.');
[P,I,D] = ndgrid(rango_Kp,rango_Ki,rango_Kd);
candidatos = unique([ganancias_base; P(:),I(:),D(:)],'rows','stable');
assert(all(isfinite(candidatos(:))) && all(candidatos(:)>=0) && ...
    all(candidatos(:)<=100) && all(any(candidatos>0,2)), ...
    'Usá ganancias entre 0 y 100 y evitá la tripleta de tres ceros.');

carpeta = fileparts(mfilename('fullpath'));
marca = string(datetime('now','Format','yyyyMMdd_HHmmss_SSS'));
sesion = fullfile(carpeta,'datos_autosintonia',marca);
base = ["pwm 255", compose("ts %d",muestreo_ms), ...
    compose("tm %d",aceleracion_ms), compose("reg %d",registro_ms), ...
    "delay 0", compose("rampa %g",rampa_s), "lim 180 150 135"];
max_seg = ceil((1000+aceleracion_ms+registro_ms)/1000)+8;
numero = size(candidatos,1);
archivos = strings(numero,1);
rmse = nan(numero,1);
velocidadInicial = nan(numero,1);
variacion = nan(numero,1);

fprintf('Se harán %d corridas de selección y una validación nueva.\n',numero);
for i = 1:numero
    g = candidatos(i,:);
    fprintf('\nCandidato %d/%d: Kp=%g, Ki=%g, Kd=%g\n',i,numero,g);
    destino = fullfile(sesion,compose("candidato_%02d",i));
    [archivos(i),medida] = capturarComparable(puerto,g,base,destino,max_seg, ...
        rampa_s,muestreo_ms,velocidadInicial(1),tolerancia_inicial_rad_s);
    rmse(i) = medida.rmse;
    velocidadInicial(i) = medida.inicial;
    variacion(i) = medida.variacion;
    fprintf('RMSE frente a la referencia: %.3f rad/s\n',rmse(i));
end

Kp = candidatos(:,1);
Ki = candidatos(:,2);
Kd = candidatos(:,3);
es_base = (1:numero).' == 1;
ranking = table(Kp,Ki,Kd,es_base,velocidadInicial,rmse,variacion,archivos, ...
    'VariableNames',{'Kp','Ki','Kd','PI_base','omega_inicial_rad_s', ...
    'RMSE_rad_s','variacion_servo_deg_s','archivo'});
ranking = sortrows(ranking,{'RMSE_rad_s','variacion_servo_deg_s'});
writetable(ranking,fullfile(sesion,'ranking_pid.csv'));
disp(ranking);
ganador = [ranking.Kp(1),ranking.Ki(1),ranking.Kd(1)];
fprintf('\nGanador: Kp=%g, Ki=%g, Kd=%g\n',ganador);
fprintf('RMSE de selección: %.3f rad/s. Ahora haremos una corrida nueva.\n',ranking.RMSE_rad_s(1));

[archivoValidacion,validacion] = capturarComparable(puerto,ganador,base, ...
    fullfile(sesion,"validacion"),max_seg,rampa_s,muestreo_ms, ...
    velocidadInicial(1),tolerancia_inicial_rad_s);
resumen = table(ganador(1),ganador(2),ganador(3),rmse(1),ranking.RMSE_rad_s(1), ...
    validacion.rmse,validacion.inicial,archivoValidacion, ...
    'VariableNames',{'Kp','Ki','Kd','RMSE_PI_base_rad_s','RMSE_seleccion_rad_s', ...
    'RMSE_validacion_rad_s','omega_inicial_rad_s','archivo_validacion'});
disp(resumen);
writetable(resumen,fullfile(sesion,'validacion_pid.csv'));

fig = figure('Name','Validación de autosintonía PID','Color','w');
plot(validacion.t,validacion.omega,'.-','DisplayName','Velocidad medida');
hold on;
plot(validacion.t,validacion.ref,'--','DisplayName','Referencia');
grid on;
legend('Location','best');
xlabel('Tiempo desde MOTOR_OFF (s)');
ylabel('Velocidad angular (rad/s)');
title(sprintf('Validación PID | RMSE %.2f rad/s',validacion.rmse));
exportgraphics(fig,fullfile(sesion,'validacion_pid.png'),'Resolution',200);
fprintf('Resultados guardados en %s\n',sesion);

function [archivo,medida] = capturarComparable(puerto,g,base,destino,max_seg,rampa_s,Ts_ms,inicial,tolerancia)
    config = [base,compose("pid %.8g %.8g %.8g",g(1),g(2),g(3))];
    while true
        orden = input('Con el disco detenido, presioná Enter. Escribí salir para cancelar: ','s');
        if strcmpi(strtrim(orden),'salir')
            error('Autosintonía cancelada antes de iniciar la corrida.');
        end
        if ~isempty(strtrim(orden)), continue; end
        archivo = capturar_abs(puerto,"p",config,destino,max_seg);
        medida = leerResultado(archivo,rampa_s,Ts_ms);
        if isnan(inicial) || abs(medida.inicial-inicial)<=tolerancia
            return;
        end
        fprintf(['Velocidad inicial %.2f rad/s frente a %.2f rad/s de la corrida base. ' ...
            'Se conserva el CSV, pero esta corrida no entra en el ranking.\n'], ...
            medida.inicial,inicial);
    end
end

function R = leerResultado(archivo,rampa_s,Ts_ms)
    T = readtable(archivo,'TextType','string');
    corte = find(T.evento=="MOTOR_OFF",1);
    assert(~contains(string(archivo),"_PARCIAL") && ...
        all(T.modo=="p") && ~isempty(corte) && any(T.evento=="FIN") && ...
        ~any(T.evento=="PERTURBACION_INICIO" | T.evento=="ANTIBLOQUEO_LIBERA"), ...
        'Se esperaba un CSV completo de control p sin perturbaciones: %s.',char(archivo));
    t0 = T.t_s(corte);
    t = round(T.t_s-t0,3);
    muestras = T.tipo=="muestra" & T.estado=="FRENANDO" & t>0;
    dentro = muestras & t<=rampa_s+1e-6;
    periodo = Ts_ms/1000;
    assert(nnz(dentro)>=2 && any(muestras & t>=rampa_s) && ...
        all(abs(diff([0;t(dentro)])-periodo)<=max(0.005,periodo*0.1)), ...
        'La ventana de frenado está incompleta o tiene un muestreo irregular: %s.',char(archivo));

    R.inicial = T.ref_rad_s(corte);
    R.t = t(dentro);
    R.omega = T.omega_rad_s(dentro);
    R.ref = T.ref_rad_s(dentro);
    servo = [T.servo_deg(corte);T.servo_deg(dentro)];
    assert(all(isfinite([R.inicial;R.omega;R.ref;servo])) && R.inicial>0 && ...
        max(abs(R.ref-R.inicial*max(0,1-R.t/rampa_s)))<=0.05, ...
        'Verificá que la ESP32 use la referencia lineal desde MOTOR_OFF: %s.',char(archivo));
    R.rmse = sqrt(mean((R.omega-R.ref).^2));
    R.variacion = sum(abs(diff(servo)))/rampa_s;
end
