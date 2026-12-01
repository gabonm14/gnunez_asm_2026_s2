# Montaje — completar con el banco real

## Conexiones previstas por el firmware
| Señal ESP32 | Destino |
|---|---|
| GPIO17 | ENA del L298N, sin jumper ENA |
| GPIO16 | IN1 |
| GPIO15 | IN2 |
| GPIO18 | Señal del servo |
| GPIO4 | Salida del sensor H206 (comprobar nivel compatible con 3.3 V) |
| GND | Tierra común de fuente, puente, sensor y ESP32 |

Motor en salidas del canal A del puente. Fuente de motor al borne correspondiente del módulo. Servo con alimentación adecuada a su modelo y tierra común; no alimentarlo desde GPIO o salida 3.3 V. El jumper regulador 5 V del módulo es distinto del jumper ENA: documentar cómo está alimentada la lógica antes de cambiarlo. Identificar el terminal señal ENA frente al poste de alimentación del jumper. Esta tabla no reemplaza la verificación de la placa exacta.

## Materiales pendientes de confirmar
- Modelo exacto de ESP32 y versión Arduino core.
- Motor: referencia, tensión y fuente/corriente disponibles.
- Módulo L298N y su alimentación de lógica.
- Servo: modelo, fuente, mecanismo y recorrido útil medido.
- Sensor óptico: módulo, tensión, nivel de salida y pulsos por vuelta verificados. Firmware supone 36 pulsos/vuelta y flanco FALLING.
- Disco: diámetro, espesor, masa, ranuras, transmisión y apoyos reales.
- Zapata/material de fricción, soporte, fijaciones y protector.

## Evidencias
1. Foto general del banco y conexiones rotuladas.
2. Foto de fijación de disco/eje y de protección contra contacto/desprendimiento.
3. Foto del recorrido calibrado de la zapata.
4. Gráfica velocidad/tiempo y orden/tiempo.
5. Límite de velocidad aprobado para el montaje y modo de cortar alimentación.

No se inventaron mediciones de masa, fuente, fuerza ni velocidad segura. PWM=255 reproduce el arranque confirmado por el usuario; el modo r mantiene giro hasta comando y requiere supervisión y corte físico accesible.
