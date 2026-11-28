; ======================================================================
; Proyecto Unidad 4: Estacion de monitoreo (simulado con USB)
; Materia:  Lenguajes de Interfaz (SCC-1014)
; Alumno:   Ernie Osuna Soto
; Horario:  8:00 - 9:00
; Docente:  Dr. Jose Luis Medina Jimenez
;
; Programa principal en MASM x86 de 32 bits (Irvine32).
; Programacion hibrida: llama a las funciones de utilerias.c con la
; convencion STDCALL (argumentos por la pila, resultado en EAX).
; Las funciones de C conservan EBX, ESI, EDI y EBP; pueden cambiar
; EAX, ECX y EDX.
; ======================================================================
INCLUDE Irvine32.inc

; ---------- Prototipos ----------
; API de Windows (kernel32): devuelve en EAX un bit por cada unidad
; disponible (bit 0 = A:, bit 1 = B:, bit 2 = C:, ...)
GetLogicalDrives PROTO

; Funciones del modulo en C (utilerias.c)
BuscarValorIni      PROTO :DWORD, :DWORD, :DWORD, :DWORD
TextoAEntero        PROTO :DWORD
EsTemperaturaValida PROTO :DWORD
ArmarFilaResultado  PROTO :DWORD, :DWORD, :DWORD, :DWORD

; ---------- Constantes ----------
FILA_ESTADO      = 3            ; renglon fijo donde se muestra el estado
ANCHO_CAMPO      = 70           ; caracteres que se limpian en ese renglon

ESPERA_SONDEO    = 500          ; ms entre cada revision de unidades
ESPERA_MONTAJE   = 1000         ; ms para que Windows termine de montar la USB
ESPERA_ESTADO    = 1500         ; ms que se deja ver un estado

TAM_INI          = 512
TAM_LECTURAS     = 4096
TAM_RESULTADOS   = 32768
TAM_SITIO        = 32
TAM_INTERVALO    = 12
TAM_TEMPERATURA  = 16
MAX_LECTURAS     = 500
INTERVALO_MAX    = 60000        ; 1 minuto entre lecturas como maximo

; Atributo de color = letra + (fondo * 16)
COLOR_ESPERA     = lightGray  + (black * 16)
COLOR_DETECTADA  = cyan       + (black * 16)
COLOR_LEYENDO    = white      + (blue  * 16)
COLOR_LECTURA    = lightGreen + (black * 16)
COLOR_FIN        = lightGreen + (black * 16)
COLOR_ERROR      = lightRed   + (black * 16)

; ======================================================================
; MACROS
; ======================================================================

;------------------------------------------------
; mEscribir: muestra una cadena terminada en 00h
; Modifica: EDX
;------------------------------------------------
mEscribir MACRO mensaje
    mov edx, OFFSET mensaje
    call WriteString
ENDM

;------------------------------------------------
; mEstado: limpia el renglon de estado y escribe un mensaje con color
; Modifica: EAX, EDX
;------------------------------------------------
mEstado MACRO mensaje, color
    mov edx, OFFSET mensaje
    mov eax, color
    call MostrarEstado
ENDM

;------------------------------------------------
; mFueraDeRango: salta a destino si valor < minimo o valor > maximo
; Comparacion sin signo (JB / JA)
;------------------------------------------------
mFueraDeRango MACRO valor, minimo, maximo, destino
    cmp valor, minimo
    jb destino
    cmp valor, maximo
    ja destino
ENDM

;------------------------------------------------
; mCopiarTexto: copia de [origen] a [destino] hasta el 00h (sin copiarlo)
; Modifica: AL, origen, destino
;------------------------------------------------
mCopiarTexto MACRO origen, destino
    LOCAL ciclo, fin
ciclo:
    mov al, [origen]
    cmp al, 0
    je fin
    mov [destino], al
    inc origen
    inc destino
    jmp ciclo
fin:
ENDM

.data
    ; ---------- Unidades ----------
    unidadesAnteriores  DWORD 0     ; mascara de la revision anterior
    unidadesNuevas      DWORD 0     ; bits que aparecieron en esta revision
    mascaraSesion       DWORD 0     ; bit de la USB de la sesion actual

    ; ---------- Sesion ----------
    intervaloMs         DWORD 0     ; INTERVALO_MS de sensor.ini
    numeroLectura       DWORD 0     ; lecturas mostradas (empieza en 1)
    manejadorArchivo    DWORD 0
    bytesLeidos         DWORD 0
    bytesResultados     DWORD 0

    ; Rutas: el primer caracter se reemplaza por la letra de la USB
    rutaIni             BYTE "?:\sensor.ini", 0
    rutaLecturas        BYTE "?:\lecturas.csv", 0
    rutaResultados      BYTE "?:\resultados.csv", 0

    claveSitio          BYTE "SITIO", 0
    claveIntervalo      BYTE "INTERVALO_MS", 0
    sitio               BYTE TAM_SITIO DUP(0)
    textoIntervalo      BYTE TAM_INTERVALO DUP(0)
    textoTemperatura    BYTE TAM_TEMPERATURA DUP(0)

    ; ---------- Buffers de archivos ----------
    bufferIni           BYTE TAM_INI DUP(0)
    bufferLecturas      BYTE TAM_LECTURAS DUP(0)
    bufferResultados    BYTE TAM_RESULTADOS DUP(0)
    encabezadoResultados BYTE "sitio,numero,temperatura_c", 0Dh, 0Ah, 0

    campoVacio          BYTE ANCHO_CAMPO DUP(' '), 0

    ; ---------- Mensajes ----------
    msgTitulo           BYTE "= ESTACION DE MONITOREO (SIMULADO CON USB) =", 0Ah, 0
    msgAyuda            BYTE "Presiona ESC para salir mientras se espera la memoria.", 0
    msgEsperando        BYTE "Esperando memoria USB...", 0
    msgDetectada        BYTE "USB detectada: ", 0
    msgLeyendo          BYTE "Leyendo archivo...", 0
    msgLectura          BYTE "Lectura ", 0
    msgDosPuntos        BYTE ": ", 0
    msgGrados           BYTE " C", 0
    msgTerminado        BYTE "Proceso terminado. Puede retirar la USB.", 0
    msgErrorAbrir       BYTE "Error al abrir lecturas.csv", 0
    msgErrorLeer        BYTE "Error al leer lecturas.csv", 0
    msgErrorDato        BYTE "Error: lecturas.csv tiene un dato invalido", 0
    msgErrorTamano      BYTE "Error: lecturas.csv es demasiado grande", 0
    msgErrorCrear       BYTE "Error al crear resultados.csv", 0
    msgErrorEscribir    BYTE "Error al escribir resultados.csv", 0

.code
; ======================================================================
; PROGRAMA PRINCIPAL
; Las unidades que ya estaban al iniciar no cuentan. Cada medio segundo
; revisa si aparecio una unidad nueva; si tiene sensor.ini ejecuta una
; sola sesion y espera a que se retire la memoria para volver a esperar.
; ======================================================================
main PROC
    mov eax, COLOR_ESPERA
    call SetTextColor
    call Clrscr
    mEscribir msgTitulo
    mEscribir msgAyuda

    call GetLogicalDrives
    mov unidadesAnteriores, eax

mpEsperar:
    mEstado msgEsperando, COLOR_ESPERA

mpRevisar:
    call ReadKey                    ; ZF = 1 si no se presiono ninguna tecla
    jz mpSinTecla
    cmp al, 1Bh                     ; ESC
    je mpSalir
mpSinTecla:
    mov eax, ESPERA_SONDEO
    call Delay

    call DetectarUnidadesNuevas     ; CF = 1: no aparecio ninguna
    jc mpRevisar

    mov eax, ESPERA_MONTAJE
    call Delay
    call BuscarPerfil               ; CF = 1: ninguna tiene sensor.ini
    jc mpRevisar                    ; sin perfil: sigue esperando

    call EjecutarSesion             ; una sola sesion por conexion
    call EsperarRetiro              ; conserva el estado final
    jmp mpEsperar

mpSalir:
    mov eax, COLOR_ESPERA
    call SetTextColor
    mov dh, FILA_ESTADO + 2
    mov dl, 0
    call Gotoxy
    exit
main ENDP

; ======================================================================
; CONSOLA
; ======================================================================

;------------------------------------------------
; MostrarEstado
; Pinta con el color nuevo todo el renglon de estado (asi se borran los
; caracteres de un mensaje anterior mas largo) y escribe el mensaje.
; El cursor queda al final para que el llamador agregue mas texto.
; Recibe:   EDX = mensaje, EAX = color
; Conserva: EAX, EDX
;------------------------------------------------
MostrarEstado PROC USES eax edx
    call SetTextColor
    push edx

    mov dh, FILA_ESTADO
    mov dl, 0
    call Gotoxy
    mov edx, OFFSET campoVacio
    call WriteString

    mov dh, FILA_ESTADO
    mov dl, 0
    call Gotoxy
    pop edx
    call WriteString
    ret
MostrarEstado ENDP

;------------------------------------------------
; MostrarLectura: "Lectura N: TEMPERATURA C" en el renglon de estado
; Recibe:   numeroLectura, textoTemperatura
; Conserva: EAX, EDX
;------------------------------------------------
MostrarLectura PROC USES eax edx
    mEstado msgLectura, COLOR_LECTURA
    mov eax, numeroLectura
    call WriteDec
    mEscribir msgDosPuntos
    mEscribir textoTemperatura
    mEscribir msgGrados
    ret
MostrarLectura ENDP

; ======================================================================
; DETECCION DE LA MEMORIA USB
; ======================================================================

;------------------------------------------------
; DetectarUnidadesNuevas
; Compara la mascara actual con la anterior. Un bit nuevo es el que
; antes valia 0 y ahora vale 1:  nuevas = actual AND (NOT anteriores)
; Recibe:   unidadesAnteriores
; Devuelve: unidadesNuevas, CF = 1 si no aparecio ninguna unidad
; Conserva: EAX, ECX, EDX
;------------------------------------------------
DetectarUnidadesNuevas PROC USES eax ecx edx
    call GetLogicalDrives           ; EAX = mascara actual
    mov edx, unidadesAnteriores
    mov unidadesAnteriores, eax     ; la actual sera la anterior la proxima vez
    not edx
    and eax, edx
    mov unidadesNuevas, eax
    cmp eax, 0
    je dnNinguna
    clc
    ret
dnNinguna:
    stc
    ret
DetectarUnidadesNuevas ENDP

;------------------------------------------------
; BuscarPerfil
; Recorre los 26 bits de unidadesNuevas (A: a Z:) con SHR. Por cada bit
; en 1 revisa si esa unidad tiene un sensor.ini valido.
; Devuelve: CF = 0 si encontro el perfil (rutas, sitio e intervalo
;           ya quedan listos), CF = 1 si ninguna unidad nueva lo tiene
; Conserva: EAX, EBX, ECX
;------------------------------------------------
BuscarPerfil PROC USES eax ebx ecx
    mov ebx, unidadesNuevas
    mov ecx, 0                      ; ECX = numero de letra (0 = A:)
bpBit:
    test ebx, 1
    jz bpSiguiente
    call RevisarUnidad
    jnc bpEncontrado
bpSiguiente:
    shr ebx, 1
    inc ecx
    cmp ecx, 26
    jb bpBit
    stc
    ret
bpEncontrado:
    clc
    ret
BuscarPerfil ENDP

;------------------------------------------------
; RevisarUnidad
; Pone la letra de la unidad en las tres rutas, lee sensor.ini y
; obtiene SITIO e INTERVALO_MS con las funciones de C.
; Recibe:   ECX = numero de letra (0 = A:, 1 = B:, ...)
; Devuelve: CF = 0 si el perfil es valido, CF = 1 si falta o esta mal
; Conserva: EAX, ECX, EDX, ESI
;------------------------------------------------
RevisarUnidad PROC USES eax ecx edx esi
    ; ---------- Letra de la unidad y su bit ----------
    mov al, cl
    add al, 'A'
    mov rutaIni, al
    mov rutaLecturas, al
    mov rutaResultados, al
    mov eax, 1
    shl eax, cl                     ; bit de esta unidad
    mov mascaraSesion, eax

    ; ---------- Leer sensor.ini completo ----------
    mov edx, OFFSET rutaIni
    call OpenInputFile
    cmp eax, INVALID_HANDLE_VALUE
    je ruSinPerfil
    mov manejadorArchivo, eax

    mov edx, OFFSET bufferIni
    mov ecx, TAM_INI - 1            ; deja 1 byte para el 00h
    call ReadFromFile               ; EAX = bytes leidos, CF = 1 si hubo error
    mov bytesLeidos, eax            ; MOV no cambia CF
    jc ruFalloLectura
    mov eax, manejadorArchivo
    call CloseFile

    mov esi, OFFSET bufferIni
    add esi, bytesLeidos
    mov BYTE PTR [esi], 0           ; solo cuentan los bytes leidos

    ; ---------- SITIO e INTERVALO_MS (funciones de C) ----------
    INVOKE BuscarValorIni, ADDR bufferIni, ADDR claveSitio, ADDR sitio, TAM_SITIO
    cmp eax, 0
    je ruSinPerfil
    INVOKE BuscarValorIni, ADDR bufferIni, ADDR claveIntervalo, ADDR textoIntervalo, TAM_INTERVALO
    cmp eax, 0
    je ruSinPerfil
    INVOKE TextoAEntero, ADDR textoIntervalo   ; -1 si no es numero
    mFueraDeRango eax, 1, INTERVALO_MAX, ruSinPerfil
    mov intervaloMs, eax
    clc
    ret

ruFalloLectura:
    mov eax, manejadorArchivo
    call CloseFile
ruSinPerfil:
    stc
    ret
RevisarUnidad ENDP

;------------------------------------------------
; EsperarRetiro
; Mantiene el estado final mientras el bit de la USB siga en 1.
; Al retirarla guarda la mascara actual para la siguiente deteccion.
; Conserva: EAX, ECX, EDX
;------------------------------------------------
EsperarRetiro PROC USES eax ecx edx
erRevisar:
    mov eax, ESPERA_SONDEO
    call Delay
    call GetLogicalDrives
    test eax, mascaraSesion
    jnz erRevisar                   ; sigue conectada
    mov unidadesAnteriores, eax
    ret
EsperarRetiro ENDP

; ======================================================================
; SESION: LEER, MOSTRAR Y GUARDAR
; Cada paso devuelve CF = 1 y EDX = mensaje de error si algo falla.
; ======================================================================

;------------------------------------------------
; EjecutarSesion
; Detectada -> leer lecturas.csv -> mostrar lecturas -> resultados.csv
; Si un paso falla muestra su mensaje en rojo y termina la sesion.
; Conserva: EAX, EDX
;------------------------------------------------
EjecutarSesion PROC USES eax edx
    mEstado msgDetectada, COLOR_DETECTADA
    mEscribir sitio
    mov eax, ESPERA_ESTADO
    call Delay

    call LeerLecturas
    jc esError
    call ProcesarLecturas
    jc esError
    call GuardarResultados
    jc esError

    mEstado msgTerminado, COLOR_FIN
    ret
esError:
    mov eax, COLOR_ERROR            ; EDX ya trae el mensaje
    call MostrarEstado
    ret
EjecutarSesion ENDP

;------------------------------------------------
; LeerLecturas
; Abre lecturas.csv, muestra "Leyendo archivo..." y lo lee completo en
; bufferLecturas. Despues del ultimo byte leido pone un 00h.
; Devuelve: CF = 1 y EDX = mensaje si no se pudo abrir, leer o es
;           mas grande que el buffer
; Conserva: EAX, ECX, ESI
;------------------------------------------------
LeerLecturas PROC USES eax ecx esi
    mov edx, OFFSET rutaLecturas
    call OpenInputFile
    cmp eax, INVALID_HANDLE_VALUE
    je llNoAbre
    mov manejadorArchivo, eax

    mEstado msgLeyendo, COLOR_LEYENDO

    mov eax, manejadorArchivo
    mov edx, OFFSET bufferLecturas
    mov ecx, TAM_LECTURAS - 1
    call ReadFromFile
    mov bytesLeidos, eax
    jc llFalloLectura
    mov eax, manejadorArchivo
    call CloseFile

    mov esi, OFFSET bufferLecturas
    add esi, bytesLeidos
    mov BYTE PTR [esi], 0

    cmp bytesLeidos, TAM_LECTURAS - 1
    jae llGrande                    ; lleno el buffer: pudo quedar texto sin leer

    mov eax, ESPERA_ESTADO          ; deja ver el estado de lectura
    call Delay
    clc
    ret

llFalloLectura:
    mov eax, manejadorArchivo
    call CloseFile
    mov edx, OFFSET msgErrorLeer
    stc
    ret
llGrande:
    mov edx, OFFSET msgErrorTamano
    stc
    ret
llNoAbre:
    mov edx, OFFSET msgErrorAbrir
    stc
    ret
LeerLecturas ENDP

;------------------------------------------------
; ProcesarLecturas
; Salta el encabezado (temperatura_c) y toma un renglon a la vez:
; lo valida en C, lo muestra, arma su fila de resultados en C y espera
; el intervalo. Los renglones en blanco se ignoran.
; ESI recorre bufferLecturas y EDI va llenando bufferResultados.
; Devuelve: bytesResultados, CF = 1 y EDX = mensaje si hay un dato
;           invalido o demasiadas lecturas
; Conserva: EAX, ECX, ESI, EDI
;------------------------------------------------
ProcesarLecturas PROC USES eax ecx esi edi
    mov numeroLectura, 0
    mov edi, OFFSET bufferResultados
    mov esi, OFFSET encabezadoResultados
    mCopiarTexto esi, edi

    mov esi, OFFSET bufferLecturas
    call SaltarLinea                ; encabezado del CSV de entrada

plRenglon:
    cmp BYTE PTR [esi], 0
    je plFin                        ; fin del texto
    call CopiarLinea                ; ECX = longitud, CF = 1 si es muy larga
    jc plDatoInvalido
    cmp ecx, 0
    je plRenglon                    ; renglon en blanco

    INVOKE EsTemperaturaValida, ADDR textoTemperatura
    cmp eax, 0
    je plDatoInvalido
    cmp numeroLectura, MAX_LECTURAS
    jae plDemasiadas

    inc numeroLectura
    call MostrarLectura
    INVOKE ArmarFilaResultado, edi, ADDR sitio, numeroLectura, ADDR textoTemperatura
    add edi, eax                    ; EAX = bytes de la fila

    mov eax, intervaloMs
    call Delay
    jmp plRenglon

plFin:
    mov eax, edi
    sub eax, OFFSET bufferResultados
    mov bytesResultados, eax
    clc
    ret
plDatoInvalido:
    mov edx, OFFSET msgErrorDato
    stc
    ret
plDemasiadas:
    mov edx, OFFSET msgErrorTamano
    stc
    ret
ProcesarLecturas ENDP

;------------------------------------------------
; SaltarLinea: avanza ESI hasta despues del siguiente 0Ah (o hasta 00h)
; Recibe/Devuelve: ESI
; Conserva: EAX
;------------------------------------------------
SaltarLinea PROC USES eax
slCaracter:
    mov al, [esi]
    cmp al, 0
    je slFin
    inc esi
    cmp al, 0Ah
    jne slCaracter
slFin:
    ret
SaltarLinea ENDP

;------------------------------------------------
; CopiarLinea
; Copia el renglon actual a textoTemperatura (sin 0Dh/0Ah) y deja ESI
; al inicio del siguiente renglon.
; Recibe:   ESI = inicio del renglon
; Devuelve: ECX = caracteres copiados, ESI = siguiente renglon
;           CF  = 1 si el renglon no cabe en textoTemperatura
; Conserva: EAX, EDI
;------------------------------------------------
CopiarLinea PROC USES eax edi
    mov edi, OFFSET textoTemperatura
    mov ecx, 0
clCaracter:
    mov al, [esi]
    cmp al, 0
    je clTerminar                   ; ultimo renglon sin salto de linea
    cmp al, 0Dh
    je clFinRenglon
    cmp al, 0Ah
    je clFinRenglon
    cmp ecx, TAM_TEMPERATURA - 1
    jae clLarga
    mov [edi], al
    inc edi
    inc esi
    inc ecx
    jmp clCaracter
clFinRenglon:
    call SaltarLinea                ; salta el 0Dh 0Ah
clTerminar:
    mov BYTE PTR [edi], 0
    clc
    ret
clLarga:
    stc
    ret
CopiarLinea ENDP

;------------------------------------------------
; GuardarResultados
; Crea (o reemplaza) resultados.csv en la USB y escribe el buffer.
; Comprueba que se escribieron todos los bytes y siempre cierra.
; Devuelve: CF = 1 y EDX = mensaje si no se pudo crear o escribir
; Conserva: EAX, ECX
;------------------------------------------------
GuardarResultados PROC USES eax ecx
    mov edx, OFFSET rutaResultados
    call CreateOutputFile
    cmp eax, INVALID_HANDLE_VALUE
    je grNoCrea
    mov manejadorArchivo, eax

    mov eax, manejadorArchivo
    mov edx, OFFSET bufferResultados
    mov ecx, bytesResultados
    call WriteToFile                ; EAX = bytes realmente escritos
    cmp eax, bytesResultados
    jne grFallo

    mov eax, manejadorArchivo
    call CloseFile
    clc
    ret

grFallo:
    mov eax, manejadorArchivo
    call CloseFile                  ; se cierra aunque haya fallado
    mov edx, OFFSET msgErrorEscribir
    stc
    ret
grNoCrea:
    mov edx, OFFSET msgErrorCrear
    stc
    ret
GuardarResultados ENDP

END main
