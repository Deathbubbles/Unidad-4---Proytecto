/* ======================================================================
   Proyecto Unidad 4: Estacion de monitoreo (simulado con USB)
   Modulo en C (programacion hibrida)
   Materia:  Lenguajes de Interfaz (SCC-1014)
   Alumno:   Ernie Osuna Soto
   Horario:  8:00 - 9:00
   Docente:  Dr. Jose Luis Medina Jimenez

   Estas funciones las llama main.asm con la convencion STDCALL:
   los argumentos llegan por la pila, el resultado regresa en EAX y la
   funcion retira sus propios argumentos al terminar.
   No se usa ninguna funcion de la biblioteca de C (ni printf ni
   sprintf) porque el punto de entrada del programa es main de MASM.
   ====================================================================== */

/* Desactiva las revisiones en tiempo de ejecucion del modo Debug,
   que necesitarian la biblioteca de C inicializada. */
#pragma runtime_checks("", off)

/* ----------------------------------------------------------------------
   BuscarValorIni
   Busca un renglon "CLAVE=valor" dentro del texto de sensor.ini y copia
   el valor (sin el fin de linea) en destino, terminado en 00h.
   Devuelve: longitud del valor, o 0 si la clave no existe, el valor
             esta vacio o no cabe en destino.
   ---------------------------------------------------------------------- */
int __stdcall BuscarValorIni(const char *texto, const char *clave,
                             char *destino, int maximo)
{
    int i = 0, j, n;

    while (texto[i] != '\0') {
        /* Solo se compara al inicio de cada renglon */
        if (i == 0 || texto[i - 1] == '\n') {
            j = 0;
            while (clave[j] != '\0' && texto[i + j] == clave[j])
                j++;

            if (clave[j] == '\0' && texto[i + j] == '=') {
                /* Se encontro la clave: copiar el valor */
                i = i + j + 1;
                n = 0;
                while (texto[i] != '\0' && texto[i] != '\r' && texto[i] != '\n') {
                    if (n >= maximo - 1)
                        return 0;               /* no cabe */
                    destino[n] = texto[i];
                    n++;
                    i++;
                }
                while (n > 0 && destino[n - 1] == ' ')
                    n--;                        /* quita espacios al final */
                destino[n] = '\0';
                return n;
            }
        }
        i++;
    }
    return 0;
}

/* ----------------------------------------------------------------------
   TextoAEntero
   Convierte un texto de 1 a 9 digitos a entero.
   Devuelve: el numero, o -1 si esta vacio o tiene otro caracter.
   ---------------------------------------------------------------------- */
int __stdcall TextoAEntero(const char *texto)
{
    int i = 0, valor = 0;

    if (texto[0] == '\0')
        return -1;
    while (texto[i] != '\0') {
        if (texto[i] < '0' || texto[i] > '9' || i >= 9)
            return -1;
        valor = valor * 10 + (texto[i] - '0');
        i++;
    }
    return valor;
}

/* ----------------------------------------------------------------------
   EsTemperaturaValida
   Acepta: signo '-' opcional, uno o mas digitos y, si hay punto
   decimal, al menos un digito despues ("24", "24.6", "-3.25").
   Devuelve: 1 si es valida, 0 si no.
   ---------------------------------------------------------------------- */
int __stdcall EsTemperaturaValida(const char *texto)
{
    int i = 0, digitos = 0;

    if (texto[i] == '-')
        i++;
    while (texto[i] >= '0' && texto[i] <= '9') {
        i++;
        digitos++;
    }
    if (digitos == 0)
        return 0;
    if (texto[i] == '.') {
        i++;
        digitos = 0;
        while (texto[i] >= '0' && texto[i] <= '9') {
            i++;
            digitos++;
        }
        if (digitos == 0)
            return 0;                       /* "24." sin decimales */
    }
    return texto[i] == '\0';                /* no debe quedar nada mas */
}

/* ----------------------------------------------------------------------
   ArmarFilaResultado
   Escribe en destino una fila de resultados.csv:
       sitio,numero,temperatura + 0Dh 0Ah
   Devuelve: cuantos bytes escribio (main.asm avanza EDI con ese valor).
   ---------------------------------------------------------------------- */
int __stdcall ArmarFilaResultado(char *destino, const char *sitio,
                                 int numero, const char *temperatura)
{
    int n = 0, i, divisor;

    for (i = 0; sitio[i] != '\0'; i++)
        destino[n++] = sitio[i];
    destino[n++] = ',';

    /* Numero a texto: se busca la potencia de 10 mas grande y se
       escribe un digito por cada division */
    divisor = 1;
    while (numero / divisor >= 10)
        divisor = divisor * 10;
    while (divisor > 0) {
        destino[n++] = (char)('0' + (numero / divisor) % 10);
        divisor = divisor / 10;
    }
    destino[n++] = ',';

    for (i = 0; temperatura[i] != '\0'; i++)
        destino[n++] = temperatura[i];
    destino[n++] = '\r';
    destino[n++] = '\n';
    return n;
}
