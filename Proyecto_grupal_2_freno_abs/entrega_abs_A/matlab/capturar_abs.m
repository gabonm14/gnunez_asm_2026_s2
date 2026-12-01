function archivo = capturar_abs(puerto, modo, configuracion, carpeta, maxSeg)
% Ejemplo: capturar_abs("COM3","m",["ts 100","tm 8000"],"datos",30)
% Configuracion de b/p debe incluir lim con valores medidos: NO inventarlos.
if nargin<3, configuracion=strings(0,1); end
if nargin<4, carpeta="datos"; end
if nargin<5, maxSeg=45; end
assert(any(string(modo)==["m","b","p","f","r"]),'Modo invalido');
if ~isfolder(carpeta), mkdir(carpeta); end
marca=string(datetime('now','Format','yyyyMMdd_HHmmss_SSS'));
base=fullfile(carpeta,"ensayo_"+string(modo)+"_"+marca);
archivo=base+".csv";
s=serialport(puerto,115200,'Timeout',1);
configureTerminator(s,"LF");
limpieza=onCleanup(@() parar(s));
pause(2);flush(s,"input");
log=strings(0,1); datos=strings(0,1); encabezado=""; completo=false;
try
    for cmd=reshape(string(configuracion),1,[])
        writeline(s,cmd); ack=false; reloj=tic;
        while toc(reloj)<3
            if s.NumBytesAvailable==0, pause(0.01);continue; end
            l=strip(string(readline(s)));log(end+1)=l;
            if startsWith(l,"#ERROR"), error('%s',l); end
            if l=="#OK", ack=true; break; end
        end
        assert(ack,'No se confirmo la configuracion: %s',cmd);
    end
    writeline(s,modo); reloj=tic;
    while toc(reloj)<maxSeg
        if s.NumBytesAvailable==0, pause(0.01);continue; end
        l=strip(string(readline(s)));log(end+1)=l;
        if startsWith(l,"#ERROR"), error('%s',l); end
        if startsWith(l,"t_s,tipo,"), encabezado=l;continue; end
        if strlength(encabezado)>0 && ~startsWith(l,"#") && strlength(l)>0
            datos(end+1)=l;
            if endsWith(l,",FIN"), completo=true;break;end
        end
    end
catch err
    parar(s);
    writelines(log,base+"_serial.txt");
    if strlength(encabezado)>0, writelines([encabezado;datos(:)],base+"_PARCIAL.csv"); end
    rethrow(err);
end
parar(s);
writelines(log,base+"_serial.txt");
if ~completo, archivo=base+"_PARCIAL.csv";warning('Ensayo incompleto; se envio x.'); end
assert(strlength(encabezado)>0,'No se recibio encabezado. Revisar firmware.');
writelines([encabezado;datos(:)],archivo);
D=readtable(archivo,'TextType','string');D=D(D.tipo=="muestra",:);
figure;subplot(2,1,1);plot(D.t_s,D.omega_rad_s,D.t_s,D.ref_rad_s);
grid on;legend('Medida','Referencia');ylabel('rad/s');
subplot(2,1,2);stairs(D.t_s,D.servo_deg);grid on;xlabel('s');ylabel('Orden servo (grados)');
fprintf('Guardado: %s\n',archivo);
end
function parar(s)
try, writeline(s,"x"); catch, end
end
