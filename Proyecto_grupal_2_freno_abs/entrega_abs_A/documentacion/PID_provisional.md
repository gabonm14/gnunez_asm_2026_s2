# PID provisional — pendiente de modelo y comparación con la tarea
Entrada: velocidad angular en rad/s. Salida: u normalizada [0,1], interpolada entre abierto y máximo útil. El primer contacto se guarda para caracterización; no se compensa automáticamente la zona muerta.

Cada actualización usa dt real. Error e[k]=omega[k]-r[k].
Referencia r[k]=omega0*max(0,1-(t-t_apagado)/Trampa).
Derivada sobre medición: d_raw=(omega[k]-omega[k-1])/dt;
d[k]=d[k-1]+dt/(tauD+dt)*(d_raw-d[k-1]).
Candidato integral Ic=I+Ki*e*dt.
v=Kp*e+Ic+Kd*d.
Aceptar Ic solo si v está entre 0 y 1, o si v>1 y e<0, o si v<0 y e>0.
u=clip(Kp*e+I+Kd*d,0,1).
Orden=round(abierto+u*(maximo-abierto)).

Es un PID con derivada filtrada sobre medición (evita la patada por cambio de referencia) e integración condicional antiwindup. Reset de estados entre ensayos. Ganancias con unidades coherentes a rad/s y segundos, no RPM. Kp: s/rad; Ki: 1/rad; Kd: s²/rad. tauD en segundos.

No equivale a un único PID ideal aplicado completamente al error porque la derivada usa medición. Para justificar Laplace/Z y polos de lazo cerrado debe formularse esta estructura y usar el modelo experimental con el signo correcto del freno. La derivada filtrada corresponde a un filtro discretizado mediante Euler hacia atrás; la integral usa acumulación rectangular. Con muestreo nominal fijo h, D(z)=(1-z^-1)/(h+tauD*(1-z^-1)), I(z)=Ki*h/(1-z^-1), en el régimen sin saturación y con integración habilitada. El análisis lineal no describe directamente saturación ni zona muerta. Medir variación de dt y verificar estabilidad antes de asignar ganancias finales.

No se incluyeron valores finales ni análisis de polos inventados. Pendiente: código de tarea, modelo validado, periodo definitivo, ganancias iniciales justificadas y ajuste físico. Esta entrega no implementa extras antibloqueo, ganancias por regiones o identificación automática.
