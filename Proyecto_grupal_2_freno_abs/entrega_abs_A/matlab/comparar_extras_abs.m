%% Elegí el punto extra y luego seleccioná los dos CSV que solicita el script.
experimento = "recuperacion";  % "recuperacion" o "antibloqueo"
banda_rad_s = 2;
tiempo_en_banda_s = 0.6;
fin_rampa_s = 10;

switch experimento
    case "recuperacion"
        nombres = ["PI sin perturbación"; "PI con apertura programada"];
    case "antibloqueo"
        nombres = ["Perturbación externa sin detector"; "Perturbación externa con detector"];
    otherwise
        error('Elegí recuperacion o antibloqueo.');
end

carpeta = fileparts(mfilename('fullpath'));
datos = cell(2,1);
eventos = cell(2,1);
omegaInicial = nan(2,1);
for i = 1:2
    [archivo,ruta] = uigetfile(fullfile(carpeta,'datos_extras','*.csv'), ...
        char("Elegí: " + nombres(i)));
    if isequal(archivo,0), return; end
    T = readtable(fullfile(ruta,archivo),'TextType','string');
    E = T(T.tipo=="evento",:);
    off = find(E.evento=="MOTOR_OFF",1);
    assert(~isempty(off) && all(T.modo=="p") && any(E.evento=="FIN"), ...
        'El CSV debe corresponder a un ensayo p completo.');
    t0 = E.t_s(off);
    omegaInicial(i) = E.ref_rad_s(off);
    E.t_s = round(E.t_s-t0,3);
    D = T(T.tipo=="muestra" & T.t_s>t0,:);
    D.t_s = round(D.t_s-t0,3);
    datos{i} = D;
    eventos{i} = E;
end

fig = figure('Name',char(experimento),'Color','w');
panel = tiledlayout(fig,3,1);
vel = nexttile(panel); hold(vel,'on');
servo = nexttile(panel); hold(servo,'on');
err = nexttile(panel); hold(err,'on');
colores = lines(2);
for i = 1:2
    D = datos{i};
    plot(vel,D.t_s,D.omega_rad_s,'Color',colores(i,:),'DisplayName',nombres(i));
    plot(vel,D.t_s,D.ref_rad_s,'--','Color',colores(i,:),'HandleVisibility','off');
    stairs(servo,D.t_s,D.servo_deg,'Color',colores(i,:));
    plot(err,D.t_s,D.omega_rad_s-D.ref_rad_s,'Color',colores(i,:));
end
ejes = [vel servo err];
ylabel(vel,'Velocidad (rad/s)');
ylabel(servo,'Orden servo (°)');
ylabel(err,'Error (rad/s)');
xlabel(err,'Tiempo desde MOTOR_OFF (s)');
legend(vel,'Location','best');
title(vel,'Medición en línea continua y referencia en línea discontinua');
linkaxes(ejes,'x');
xlim(vel,[0,fin_rampa_s+1]);
for ax = ejes, grid(ax,'on'); end

inicioPulso = tiempoEvento(eventos{2},"PERTURBACION_INICIO");
finPulso = tiempoEvento(eventos{2},"PERTURBACION_FIN");
if experimento=="recuperacion"
    assert(isfinite(inicioPulso) && isfinite(finPulso) && ...
        isnan(tiempoEvento(eventos{1},"PERTURBACION_INICIO")), ...
        'Usá rec_base primero y rec_pulso después. Revisá si el firmware omitió el pulso.');
    yline(err,banda_rad_s,':');
    yline(err,-banda_rad_s,':');
    for ax = ejes
        xline(ax,inicioPulso,':','Abre');
        xline(ax,finPulso,':','Vuelve PI');
    end

    pico = nan(2,1);
    tRec = NaN;
    for i = 1:2
        D = datos{i};
        t = D.t_s;
        errorAbs = abs(D.omega_rad_s-D.ref_rad_s);
        enVentana = t>=inicioPulso & t<=min(finPulso+tiempo_en_banda_s,fin_rampa_s);
        if any(enVentana), pico(i) = max(errorAbs(enVentana)); end
        if i==2
            for k = find(t>=finPulso & t+tiempo_en_banda_s<=fin_rampa_s+1e-6).'
                ultimo = find(t>=t(k)+tiempo_en_banda_s-1e-6,1);
                if ~isempty(ultimo) && t(ultimo)<=fin_rampa_s && ...
                        all(errorAbs(k:ultimo)<=banda_rad_s)
                    tRec = t(k);
                    break;
                end
            end
        end
    end
    disp(table(nombres,omegaInicial,pico,'VariableNames', ...
        {'Ensayo','VelocidadInicial_rad_s','ErrorPico_rad_s'}));
    if isfinite(tRec)
        xline(err,tRec,'--','Entrada sostenida a la banda');
        fprintf('Tiempo de recuperación desde el fin de la perturbación: %.2f s.\n',tRec-finPulso);
    else
        fprintf('La corrida perturbada no se mantuvo en la banda antes de terminar la rampa.\n');
    end
    if isfinite(pico(2)) && pico(2)<=banda_rad_s
        fprintf('El pico de la ventana analizada quedó dentro de la banda. No se observó salida.\n');
    end
else
    assert(isnan(inicioPulso) && isnan(tiempoEvento(eventos{1},"PERTURBACION_INICIO")) && ...
        isnan(tiempoEvento(eventos{1},"ANTIBLOQUEO_LIBERA")), ...
        'Elegí ab_sin primero y ab_con después.');
    E = eventos{2};
    liberaciones = E.t_s(E.evento=="ANTIBLOQUEO_LIBERA");
    retornos = E.t_s(E.evento=="ANTIBLOQUEO_RETORNO");
    for t = liberaciones.'
        xline(servo,t,'--','Libera');
    end
    for t = retornos.'
        xline(servo,t,':','Retoma PI');
    end
    disp(table(nombres,omegaInicial));
    if isempty(liberaciones)
        fprintf('El detector no registró liberaciones. Revisá #detector en el TXT.\n');
    else
        fprintf('Liberaciones desde MOTOR_OFF (s): %s\n', mat2str(liberaciones.'));
    end
end
exportgraphics(panel,fullfile(carpeta,char("comparativa_" + experimento + ".png")), ...
    'Resolution',200);

function t = tiempoEvento(E,nombre)
    fila = find(E.evento==nombre,1);
    t = NaN;
    if ~isempty(fila), t = E.t_s(fila); end
end
