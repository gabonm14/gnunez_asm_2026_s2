%% Elegí una prueba y dale Run
ensayo = "rec_pulso";  % "rec_base", "rec_pulso", "ab_sin", "ab_con"
puerto = "COM8";
muestreo_ms = 100;
aceleracion_ms = 8000;
registro_ms = 13000;
rampa_s = 5;

% Solo se aplica en rec_pulso. u=0 ordena abrir el freno.
inicio_pulso_ms = 1000;
duracion_pulso_ms = 400;

% Solo se usa en ab_con. Ajustar con datos del piloto.
umbral_rad_s2 = 5.0;
ventana_detector_ms = 600;
liberacion_ms = 600;

carpeta = fileparts(mfilename('fullpath'));
switch ensayo
    case {"rec_base","ab_sin"}
        escenario = 0;
    case "rec_pulso"
        escenario = 1;
    case "ab_con"
        escenario = 2;
    otherwise
        error('Elegí rec_base, rec_pulso, ab_sin o ab_con.');
end

config = ["pwm 255", compose("ts %d", muestreo_ms), ...
    compose("tm %d", aceleracion_ms), compose("reg %d", registro_ms), ...
    "delay 0", compose("rampa %g", rampa_s), "lim 180 150 135", "pid 0.30 0.06 0", ...
    compose("extra %d", escenario), ...
    compose("pulso %d %d 1", inicio_pulso_ms, duracion_pulso_ms), ...
    compose("detector %.4g %d %d", umbral_rad_s2, ventana_detector_ms, liberacion_ms)];

max_seg = ceil((1000 + aceleracion_ms + registro_ms)/1000) + 8;
archivo = capturar_abs(puerto, "p", config, ...
    fullfile(carpeta, "datos_extras", ensayo), max_seg);
