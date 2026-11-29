#!/bin/ksh
# =====================================================================
# pruebas_crisis.sh - Pruebas automaticas de la practica 2 (crisis)
#
# Uso (en Encina, en la carpeta donde esta crisis.c):
#     ksh pruebas_crisis.sh              prueba rapida (2 o 3 minutos)
#     ksh pruebas_crisis.sh completo     prueba larga  (unos 8 minutos)
#     ksh pruebas_crisis.sh hijo         solo la prueba de matar un hijo
#
# No borra nada. Deja ficheros pc_*.out y pc_*.err con la salida de cada
# prueba. Cuando termines los puedes borrar tu con:
#     rm pc_*.out pc_*.err
#
# Solo usa ordenes basicas (ps, grep, awk, sed, kill, sleep, od, wc).
# Envia las senales por numero (kill -2 = SIGINT, kill -15 = SIGTERM)
# porque asi lo pide la sesion 9 para Solaris.
# =====================================================================

MODO=$1
LOGNAME=${LOGNAME:-${USER:-`id -un`}}
EXE=./crisis
FRASE="Programa acabado correctamente"
NPASS=0
NFAIL=0

resultado() {
    # $1 = 0 si va bien, otro valor si falla; $2 = descripcion
    if [ "$1" = "0" ]; then
        echo "PASS  $2"
        NPASS=`expr $NPASS + 1`
    else
        echo "FAIL  $2"
        NFAIL=`expr $NFAIL + 1`
    fi
}

contar_procesos() {
    # procesos crisis vivos o zombies de este usuario
    ps -u $LOGNAME -o comm 2>/dev/null | egrep -c 'crisis|defunct'
}

limpiar() {
    pkill -x crisis 2>/dev/null
    sleep 1
}

trap 'echo; echo "Interrumpido: mato los crisis que queden"; limpiar; exit 1' 2 15

vivo() {
    # verdadero si el proceso $1 existe y no es un zombie
    E=`ps -p $1 -o s 2>/dev/null | sed 1d | tr -d ' '`
    [ -n "$E" ] && [ "$E" != "Z" ]
}

esperar_fin() {
    # espera hasta 10 s a que termine el proceso $1. SALIO=1 si termino
    j=0
    while vivo $1 && [ $j -lt 10 ]; do
        sleep 1
        j=`expr $j + 1`
    done
    if vivo $1; then
        SALIO=0
        kill -9 $1 2>/dev/null
    else
        SALIO=1
    fi
}

leerfich() {
    # escribe "maximo vivos" leyendo contador.txt (dos enteros de 4 bytes)
    [ -f contador.txt ] || return 1
    LF=`od -An -td4 contador.txt 2>/dev/null`
    if [ -z "$LF" ]; then
        LF=`od -D contador.txt 2>/dev/null | head -1 | sed 's/^[0-9]* *//'`
    fi
    # el od de Solaris rellena con ceros (0000000003): paso a numeros normales
    echo $LF | awk '{ if (NF >= 2) print $1 + 0, $2 + 0; else if (NF == 1) print $1 + 0 }'
}

analizar() {
    # usa: NOM N PID OUT PICO MALF FM SALIO RC
    NV=`grep -c '^V(' $OUT`
    NM=`grep -c '^M(' $OUT`
    RAROS=`grep -v '^[VM]([0-9][0-9]*)$' $OUT | grep -vc '^Programa acabado correctamente$'`
    PRIMERA=`head -1 $OUT`
    ULTIMA=`tail -1 $OUT`
    PENULT=`tail -2 $OUT | head -1`
    TALLY=`awk 'BEGIN{n='$N';t=0;mx=0;bad=0}
        {c=substr($0,1,1)
         if(c=="V"){t++; if(t>mx)mx=t; if(t>n)bad=1}
         else if(c=="M"){t--; if(t<0)bad=1}}
        END{print mx, bad}' $OUT`
    set -- $TALLY
    PT=$1
    MALT=$2
    QUEDAN=`contar_procesos`
    if [ -f contador.txt ]; then FICH=1; else FICH=0; fi

    PROB=""
    [ "$NV" -gt 0 ] || PROB="$PROB no_hay_ninguna_V"
    [ "$NV" = "$NM" ] || PROB="$PROB hay_${NV}_V_y_${NM}_M"
    [ "$RAROS" = "0" ] || PROB="$PROB lineas_con_formato_raro($RAROS)"
    [ "$PRIMERA" = "V($PID)" ] || PROB="$PROB la_primera_linea_no_es_V(matriz)"
    [ "$PENULT" = "M($PID)" ] || PROB="$PROB la_penultima_no_es_M(matriz)"
    [ "$ULTIMA" = "$FRASE" ] || PROB="$PROB la_ultima_linea_no_es_la_frase"
    [ "$MALT" = "0" ] || PROB="$PROB segun_la_salida_hubo_mas_de_N_vivos"
    [ "$PICO" -le "$N" ] || PROB="$PROB ps_vio_${PICO}_procesos_(mas_de_N)"
    [ "$MALF" = "0" ] || PROB="$PROB fichero_incorrecto($FM)"
    [ "$SALIO" = "1" ] || PROB="$PROB no_termino_al_recibir_la_senal"
    [ "$RC" = "0" ] || PROB="$PROB codigo_de_salida=$RC"
    [ "$QUEDAN" = "0" ] || PROB="$PROB quedan_${QUEDAN}_procesos"
    [ "$FICH" = "0" ] || PROB="$PROB contador.txt_sin_borrar"

    if [ -z "$PROB" ]; then
        resultado 0 "$NOM: V=$NV M=$NM pico_ps=$PICO pico_salida=$PT (max $N)"
    else
        resultado 1 "$NOM: $PROB"
        echo "      (V=$NV M=$NM pico_ps=$PICO pico_salida=$PT; mira $OUT y $ERR)"
    fi
}

ejecutar() {
    # $1 nombre  $2 N  $3 velocidad ("" = sin argumento)  $4 segundos
    # $5 senal final (2=SIGINT, 15=SIGTERM)  $6 "cpu" para medir CPU
    NOM=$1
    N=$2
    VEL=$3
    DUR=$4
    SIG=$5
    CPU=$6
    OUT=pc_$NOM.out
    ERR=pc_$NOM.err
    CPUT=""
    $EXE $N $VEL > $OUT 2> $ERR &
    PID=$!
    PICO=0
    MALF=0
    FM=""
    t=0
    while [ $t -lt $DUR ]; do
        sleep 1
        t=`expr $t + 1`
        C=`contar_procesos`
        C=${C:-0}
        if [ $C -gt $PICO ]; then PICO=$C; fi
        F=`leerfich`
        if [ -n "$F" ]; then
            set -- $F
            if [ -n "$2" ]; then
                if [ "$1" != "$N" ] || [ "$2" -lt 0 ] || [ "$2" -gt "$N" ]; then
                    MALF=`expr $MALF + 1`
                    FM="$F"
                fi
            fi
        fi
    done
    if [ "$CPU" = "cpu" ]; then
        CPUT=`ps -u $LOGNAME -o pcpu -o comm | egrep crisis | awk '{s+=$1} END{print s+0}'`
    fi
    kill -$SIG $PID
    esperar_fin $PID
    wait $PID 2>/dev/null
    RC=$?
    sleep 1
    analizar
    if [ -n "$CPUT" ]; then
        CPUI=`echo $CPUT | sed 's/\..*//'`
        case "$CPUI" in
            ""|*[!0-9]*) CPUI=0 ;;
        esac
        if [ "$CPUI" -lt 5 ]; then
            resultado 0 "$NOM: CPU total de los procesos crisis = $CPUT % (esperando ~0)"
        else
            resultado 1 "$NOM: CPU total de los procesos crisis = $CPUT % (deberia ser ~0: espera ocupada?)"
        fi
    fi
}

prueba_args() {
    MAL=0
    for A in "" "2" "35" "0" "abc" "5abc" "5.5" "-5" "1000" "3 rapido" "3 veloz x" "3 NORMAL"; do
        $EXE $A > pc_args.out 2> pc_args.err
        R=$?
        SZ=`wc -c < pc_args.out | tr -d ' '`
        if [ "$R" = "0" ] || [ "$SZ" != "0" ] || [ -f contador.txt ]; then
            echo "      argumentos '$A': rc=$R, bytes_en_stdout=$SZ (mal)"
            MAL=`expr $MAL + 1`
        fi
    done
    resultado $MAL "argumentos invalidos (12 casos): error, rc distinto de 0, nada por stdout, sin fichero"
}

lista_crisis() {
    # lineas "pid ppid comm" de los procesos crisis de este usuario
    ps -u $LOGNAME -o pid -o ppid -o comm 2>/dev/null | sed 1d | egrep crisis
}

buscar_victima() {
    # VICT = pid de un hijo (no la matriz) que tiene a su vez algun hijo
    VICT=""
    A=`lista_crisis | awk '{print $1}'`
    B=`lista_crisis | awk '{print $2}'`
    for P in $A; do
        if [ "$P" = "$PID" ]; then continue; fi
        for Q in $B; do
            if [ "$P" = "$Q" ]; then
                VICT=$P
                return
            fi
        done
    done
}

prueba_hijo() {
    NOM=hijo_muerto
    N=10
    OUT=pc_$NOM.out
    ERR=pc_$NOM.err
    $EXE $N > $OUT 2> $ERR &
    PID=$!
    VICT=""
    t=0
    echo "      (esperando a que algun hijo tenga hijos; puede tardar hasta 70 s."
    echo "       No pulses CTRL-C: escribo una linea cada 10 s para que veas que sigue)"
    while [ -z "$VICT" ] && [ $t -lt 70 ]; do
        sleep 2
        t=`expr $t + 2`
        if [ `expr $t % 10` = 0 ]; then echo "      ... $t s"; fi
        if [ $t -eq 10 ]; then
            echo "      diagnostico (pid ppid nombre de los crisis que ve ps):"
            lista_crisis | head -12 | sed 's/^/        /'
        fi
        buscar_victima
    done
    if [ -z "$VICT" ]; then
        resultado 1 "hijo_muerto: en 70 s no llego a haber un hijo con descendientes (repite la prueba)"
        kill -2 $PID
        esperar_fin $PID
        wait $PID 2>/dev/null
        limpiar
        return
    fi
    HIJOS=`lista_crisis | awk '$2=="'$VICT'" {print $1}'`
    LISTA=`echo $HIJOS`
    echo "      mato (kill -15) al hijo $VICT, que tiene como hijos: $LISTA"
    kill -15 $VICT
    j=0
    GONE=0
    while [ $j -lt 8 ]; do
        sleep 1
        j=`expr $j + 1`
        ALGUNO=0
        for X in $VICT $HIJOS; do
            if vivo $X; then ALGUNO=1; fi
        done
        if [ $ALGUNO = 0 ]; then GONE=1; break; fi
    done
    if [ $GONE = 1 ]; then
        resultado 0 "hijo_muerto: el hijo $VICT y sus descendientes murieron en $j s"
    else
        resultado 1 "hijo_muerto: el hijo $VICT o sus descendientes siguen vivos tras 8 s"
    fi
    if vivo $PID; then
        resultado 0 "hijo_muerto: la matriz sigue viva despues"
    else
        resultado 1 "hijo_muerto: la matriz murio al morir ese hijo"
    fi
    sleep 6
    kill -2 $PID
    esperar_fin $PID
    wait $PID 2>/dev/null
    RC=$?
    sleep 1
    NOM=hijo_muerto_y_fin_con_CTRL-C
    PICO=0
    MALF=0
    FM=""
    analizar
}

# ------------------------------------------------------------------
echo "=========================================================="
echo " PRUEBAS DE crisis  -  `date`"
echo " Usuario: $LOGNAME   Sistema: `uname -a`"
echo " Compilador: `gcc --version 2>&1 | head -1`"
echo "=========================================================="
if [ -f contador.txt ]; then
    echo "AVISO: ya existe contador.txt de una ejecucion anterior."
    echo "Borralo con: rm contador.txt   y vuelve a lanzar el script."
    exit 1
fi
if [ "`contar_procesos`" != "0" ]; then
    echo "AVISO: ya hay procesos crisis en marcha. Usa: pkill crisis"
    echo "y vuelve a lanzar el script."
    exit 1
fi
if ! ps -u $LOGNAME -o pid -o ppid -o s -o comm > /dev/null 2>&1; then
    echo "AVISO: este ps no admite -o pid -o ppid -o s -o comm."
    echo "El script no podra comprobar procesos. Mandame esta salida."
fi

echo
echo "=== 1. Fichero y compilacion ==="
if [ ! -f crisis.c ]; then
    echo "No encuentro crisis.c en esta carpeta."
    exit 1
fi
CR=`tr -cd '\015' < crisis.c | wc -c | tr -d ' '`
if [ "$CR" = "0" ]; then
    resultado 0 "crisis.c tiene finales de linea LF (0 retornos de carro)"
else
    resultado 1 "crisis.c tiene $CR retornos de carro (CRLF de Windows): hay que pasarlo a LF"
fi
LARGAS=`awk 'length > 79' crisis.c | wc -l | tr -d ' '`
echo "INFO  lineas de mas de 79 caracteres: $LARGAS (la sesion 6 pide ninguna)"
gcc crisis.c -o crisis > pc_compila.out 2>&1
RCC=$?
if [ "$RCC" = "0" ] && [ -x ./crisis ]; then
    resultado 0 "gcc crisis.c -o crisis compila y genera el ejecutable crisis"
else
    resultado 1 "gcc crisis.c -o crisis NO compila (codigo $RCC)"
    cat pc_compila.out
    echo "Sin ejecutable no se puede seguir. Copia esta salida y mandamela."
    exit 1
fi
NAV=`wc -l < pc_compila.out | tr -d ' '`
if [ "$NAV" != "0" ]; then
    echo "INFO  la compilacion normal escribe $NAV lineas de avisos:"
    cat pc_compila.out
fi
gcc -Wall -fsyntax-only crisis.c > pc_wall.out 2>&1
NW=`wc -l < pc_wall.out | tr -d ' '`
echo "INFO  gcc -Wall: $NW lineas de avisos (ver pc_wall.out)"

if [ "$MODO" = "hijo" ]; then
    echo
    echo "=== Solo la prueba de matar un hijo desde fuera ==="
    prueba_hijo
    limpiar
    echo
    echo "=========================================================="
    echo " RESULTADO: $NPASS pruebas correctas, $NFAIL con fallo"
    echo "=========================================================="
    exit 0
fi

echo
echo "=== 2. Argumentos incorrectos ==="
prueba_args

echo
echo "=== 3. Modo normal (con pausas de 1 a 4 s) ==="
ejecutar normal_N3 3 "" 12 2
if [ "$MODO" != "minimo" ]; then
    ejecutar normal_N5_y_CPU 5 normal 16 2 cpu
    ejecutar normal_N4_SIGTERM_externo 4 "" 10 15
fi
if [ "$MODO" = "completo" ]; then
    ejecutar normal_N10 10 "" 30 2
    ejecutar normal_N34 34 "" 30 2
fi

echo
echo "=== 4. Modo veloz (sin pausas) ==="
ejecutar veloz_N3 3 veloz 5 2
if [ "$MODO" != "minimo" ]; then
    ejecutar veloz_N5 5 veloz 5 2
    ejecutar veloz_N34 34 veloz 6 2
fi
if [ "$MODO" = "completo" ]; then
    ejecutar veloz_N10_SIGTERM_externo 10 veloz 6 15
fi

echo
echo "=== 5. Matar un hijo desde fuera: deben morir sus descendientes ==="
if [ "$MODO" != "minimo" ]; then
    prueba_hijo
fi

echo
echo "=== 6. Repeticiones cortas en veloz (busca cuelgues) ==="
REP=5
if [ "$MODO" = "completo" ]; then REP=10; fi
if [ "$MODO" = "minimo" ]; then REP=1; fi
i=1
while [ $i -le $REP ]; do
    ejecutar repeticion_$i 3 veloz 2 2
    i=`expr $i + 1`
done

limpiar
echo
echo "=========================================================="
echo " RESULTADO: $NPASS pruebas correctas, $NFAIL con fallo"
echo "=========================================================="
if [ $NFAIL -ne 0 ]; then
    echo "Copia TODA esta salida y mandamela."
fi
echo "Ficheros de salida: pc_*.out y pc_*.err (borralos con: rm pc_*.out pc_*.err)"
