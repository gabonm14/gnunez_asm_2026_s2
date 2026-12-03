%% Comparar dos ensayos del PI a partir de sus CSV
% Editá estos dos nombres. Los CSV pueden estar junto al script o en datos/.
archivoA = "muestreo_100_p_r01.csv";
archivoB = "muestreo_200_p_r01.csv";

% Duración común para comparar el seguimiento, desde MOTOR_OFF.
ventana_s = 10;
carpeta = fileparts(mfilename('fullpath'));
archivos = [archivoA; archivoB];

figura = figure('Name', 'Comparación de muestreo', 'Color', 'w');
paneles = tiledlayout(figura, 2, 1);
velocidad = nexttile(paneles);
orden = nexttile(paneles);
hold(velocidad, 'on');
hold(orden, 'on');
colores = [0 0.45 0.70; 0.71 0.26 0.03];
resultados = table();

for i = 1:numel(archivos)
    ruta = localizarCSV(archivos(i), carpeta);
    [datos, metricas] = analizarEnsayo(ruta, ventana_s);
    resultados = [resultados; metricas]; %#ok<AGROW>

    etiqueta = sprintf('Ensayo %s (%g ms)', char('A' + i - 1), metricas.Ts_ms);
    plot(velocidad, datos.t_s, datos.omega_rad_s, '-', ...
        'Color', colores(i,:), 'LineWidth', 1.4, 'DisplayName', etiqueta);
    plot(velocidad, datos.t_s, datos.ref_rad_s, '--', ...
        'Color', colores(i,:), 'LineWidth', 1.1, ...
        'DisplayName', ['Ref. ' etiqueta]);
    stairs(orden, datos.t_s, datos.servo_deg, ...
        'Color', colores(i,:), 'LineWidth', 1.4, 'DisplayName', etiqueta);
end

title(velocidad, 'Seguimiento de la rampa');
ylabel(velocidad, 'Velocidad angular (rad/s)');
title(orden, 'Orden al servo');
ylabel(orden, 'Ángulo ordenado (°)');
xlabel(orden, 'Tiempo desde el apagado del motor (s)');
legend(velocidad, 'Location', 'best');
legend(orden, 'Location', 'best');
grid(velocidad, 'on');
grid(orden, 'on');
linkaxes([velocidad, orden], 'x');
xlim(velocidad, [0, ventana_s + 2]);

disp(resultados);
fprintf('RMSE, variación y límites del servo calculados sobre los primeros %g s.\n', ventana_s);
fprintf('Parada estimada por el primer cero que se mantiene hasta el fin del registro.\n');

salida = fullfile(carpeta, 'comparativa_muestreo.png');
exportgraphics(paneles, salida, 'Resolution', 200);
fprintf('Gráfica guardada en %s\n', salida);

function ruta = localizarCSV(nombre, carpeta)
    opciones = [nombre, fullfile(carpeta, nombre), fullfile(carpeta, 'datos', nombre)];
    encontrado = find(isfile(opciones), 1);
    assert(~isempty(encontrado), 'No se encontró el CSV %s.', char(nombre));
    ruta = opciones(encontrado);
end

function [D, metricas] = analizarEnsayo(ruta, ventana_s)
    T = readtable(ruta, 'TextType', 'string');
    assert(all(string(T.modo) == "p"), ...
        'El ensayo %s debe estar en modo p.', char(ruta));

    eventos = string(T.evento);
    apagado = find(eventos == "MOTOR_OFF", 1);
    assert(~isempty(apagado) && any(eventos == "HABILITACION_PID") ...
        && any(eventos == "FIN"), 'Registro PI incompleto: %s.', char(ruta));

    t0 = T.t_s(apagado);
    inicial = T.ref_rad_s(apagado);
    ordenInicial = T.servo_deg(apagado);
    uInicial = T.u_norm(apagado);
    assert(all(isfinite([t0, inicial, ordenInicial, uInicial])), ...
        'El evento MOTOR_OFF no tiene datos válidos en %s.', char(ruta));

    muestra = string(T.tipo) == "muestra" & T.t_s > t0;
    D = T(muestra, {'t_s', 'omega_rad_s', 'ref_rad_s', 'servo_deg', 'u_norm'});
    D.t_s = round(D.t_s - t0, 3);
    assert(height(D) >= 2 && D.t_s(end) >= ventana_s && all(diff(D.t_s) > 0), ...
        'Muestras insuficientes o tiempos inválidos en %s.', char(ruta));
    assert(all(isfinite(D{:,:}), 'all'), ...
        'Hay muestras incompletas después de MOTOR_OFF en %s.', char(ruta));

    Ts_ms = 1000 * median(diff(D.t_s));
    dentro = D.t_s <= ventana_s;
    error = D.omega_rad_s(dentro) - D.ref_rad_s(dentro);
    RMSE_rad_s = sqrt(mean(error.^2));
    variacion_deg_por_s = sum(abs(diff([ordenInicial; D.servo_deg(dentro)]))) / ventana_s;

    % Cada orden se mantiene hasta que llega la siguiente muestra.
    antes = D.t_s < ventana_s;
    duracion = diff([0; D.t_s(antes); ventana_s]);
    u = [uInicial; D.u_norm(antes)];
    abierto_pct = 100 * sum(duracion(u == 0)) / ventana_s;
    max_freno_pct = 100 * sum(duracion(u == 1)) / ventana_s;

    % Exigir al menos 0.6 s de ceros al final para estimar la parada.
    ultimoMovimiento = find(D.omega_rad_s > 0, 1, 'last');
    parada_s = NaN;
    if ~isempty(ultimoMovimiento) && ultimoMovimiento < height(D)
        primerCero = D.t_s(ultimoMovimiento + 1);
        if D.t_s(end) - primerCero >= 0.6 - 1e-6
            parada_s = primerCero;
        end
    end

    [~, nombre, extension] = fileparts(ruta);
    archivo = nombre + extension;
    omega_inicial_rad_s = inicial;
    metricas = table(archivo, Ts_ms, omega_inicial_rad_s, RMSE_rad_s, ...
        variacion_deg_por_s, abierto_pct, max_freno_pct, parada_s);

    % En t = 0, la referencia conserva la última velocidad medida.
    D = [array2table([0, inicial, inicial, ordenInicial, uInicial], ...
        'VariableNames', D.Properties.VariableNames); D];
end
