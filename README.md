# Proyecto Unidad 4: Estación de monitoreo (simulado con USB)

**Tecnológico Nacional de México, Campus Culiacán**
Lenguajes de Interfaz (SCC-1014) · Unidad 4: Programación de dispositivos
Docente: Dr. José Luis Medina Jiménez
Alumno: Ernie Osuna Soto · Horario: 8:00 - 9:00

Programa en MASM x86 de 32 bits (Irvine32) que espera a que se conecte una memoria USB, lee `sensor.ini` y `lecturas.csv` de su raíz, muestra cada temperatura en un renglón fijo de la consola con colores según el estado y genera `resultados.csv` en la misma memoria.

## Programación híbrida

| Módulo | Lenguaje | Responsabilidad |
|---|---|---|
| `src/main.asm` | MASM x86 32 bits | Programa principal: detección de la USB con `GetLogicalDrives` y operaciones de bits, apertura, lectura y escritura de archivos, recorrido del CSV, consola (`Gotoxy`, `SetTextColor`, `Delay`) |
| `src/utilerias.c` | C | Funciones de texto que llama MASM: `BuscarValorIni`, `TextoAEntero`, `EsTemperaturaValida`, `ArmarFilaResultado` |

Las funciones de C usan la convención **STDCALL**: MASM las declara con `PROTO` y las llama con `INVOKE`, los argumentos van por la pila, el resultado regresa en `EAX` y cada función retira sus propios argumentos.

## Estructura del repositorio

```
src/main.asm          programa principal (MASM)
src/utilerias.c       módulo en C
usb/sensor.ini        perfil que se copia a la raíz de la USB
usb/lecturas.csv      mediciones simuladas que se copian a la raíz de la USB
evidencias/           resultados.csv generado y capturas de las pruebas
reporte/              reporte del proyecto en PDF
```

## Cómo compilar (Visual Studio + Irvine32)

1. Abre tu proyecto de plantilla de Irvine32 (plataforma **x86 / Win32**).
2. Agrega `main.asm` y `utilerias.c` al proyecto (*Agregar → Elemento existente*).
3. Compila y ejecuta con **Ctrl + F5**.

`utilerias.c` desactiva las revisiones del modo Debug con `#pragma runtime_checks`. Si al enlazar aparece un error de símbolo externo sin resolver (por ejemplo `__CheckForDebuggerJustMyCode` o `__RTC_...`), abre las propiedades de **utilerias.c** y pon:

- *C/C++ → General → Compatibilidad con Solo mi código*: **No**
- *C/C++ → Generación de código → Comprobaciones básicas en tiempo de ejecución*: **Predeterminado**
- *C/C++ → Generación de código → Comprobación de seguridad*: **Deshabilitar (/GS-)**

Si MASM marca que `GetLogicalDrives` ya está definido, borra su línea `PROTO` en `main.asm`.

## Cómo usarlo

1. Copia `usb/sensor.ini` y `usb/lecturas.csv` a la **raíz** de la memoria USB.
2. Inicia el programa **con la memoria desconectada**.
3. Conecta la memoria. El programa avanza solo por los estados y deja `resultados.csv` en la USB.
4. Retira la memoria para volver a la espera. **ESC** cierra el programa mientras espera.

| Estado | Mensaje | Color |
|---|---|---|
| Espera | `Esperando memoria USB...` | gris claro sobre negro |
| Detección | `USB detectada: Tanque_A` | cian sobre negro |
| Lectura | `Leyendo archivo...` | blanco sobre azul |
| Lecturas | `Lectura 1: 24.6 C` | verde claro sobre negro |
| Fin | `Proceso terminado. Puede retirar la USB.` | verde claro sobre negro |
| Error | `Error al abrir lecturas.csv` | rojo claro sobre negro |

## Pruebas

| Prueba | Qué hacer | Resultado esperado |
|---|---|---|
| Conexión con archivos válidos | Iniciar sin la USB y conectarla | Inicia sin tecla y pasa por espera, detección, lectura y fin |
| Verificación de resultados | Comparar `lecturas.csv`, la consola y `resultados.csv` | Mismas temperaturas, mismo orden, con sitio y numeración |
| Memoria conectada al terminar | Dejar la USB al ver el mensaje final | Conserva el estado final; la sesión corre una sola vez |
| Reconexión con lectura distinta | Retirar, cambiar un valor del CSV y reconectar | Vuelve a esperar y procesa el valor nuevo sin recompilar |
| Archivo de entrada faltante | Conectar la USB con `sensor.ini` y sin `lecturas.csv` | Error en rojo; al retirar vuelve a esperar |
