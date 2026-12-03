%% Editá aquí la prueba que querés correr
puerto = "COM8";
modo = "p";             % "m" giro libre, "f" servo, "b" fijo, "p" PID
angulo_fijo = 140;      % Solo se usa en "f" y "b"

%% Calibración
abierto = 180;
contacto = 150;
maximo = 135;

%% Configuración del ensayo
pwm = 255;
muestreo_ms = 100;
aceleracion_ms = 8000;
registro_ms = 12000;
rampa_s = 10;            % Referencia registrada, usada por el PID en "p"

%% Completar cuando diseñen el PID
Kp = 0.30;
Ki = 0.06;
Kd = 0.2;

%% Captura
carpeta = fileparts(mfilename('fullpath'));

config = [compose("pwm %d", pwm), ...
    compose("ts %d", muestreo_ms), ...
    compose("tm %d", aceleracion_ms), ...
    compose("reg %d", registro_ms), ...
    "delay 0", ...
    compose("rampa %g", rampa_s), ...
    compose("lim %d %d %d", abierto, contacto, maximo)];

switch modo
    case "m"
        % El freno queda abierto todo el ensayo.

    case {"f", "b"}
        config(end+1) = compose("fijo %d", angulo_fijo);

    case "p"
        assert(all(isfinite([Kp Ki Kd])) && all([Kp Ki Kd] >= 0) ...
            && any([Kp Ki Kd] > 0), ...
            'Ingresá las ganancias del PID antes de correr p.');
        config(end+1) = compose("pid %.8g %.8g %.8g", Kp, Ki, Kd);

    otherwise
        error('Modo inválido. Usá m, f, b o p.');
end

max_seg = ceil((1000 + aceleracion_ms + registro_ms)/1000) + 8;
archivo = capturar_abs(puerto, modo, config, ...
    fullfile(carpeta, "datos"), max_seg);