#define __USE_POSIX  //sigaction, kill
#include<stdio.h> 
#include<stdlib.h>
#include<string.h>
#include<unistd.h> //fork, write, read, close, lseek, sleep, lockf, unlink, getpid
#include <sys/types.h> //pid_t
#include <sys/stat.h> //constantes de los permisos de los ficheros
#include<time.h>
#include <fcntl.h> //O_RDWR, O_CREAT, O_TRUNC
#include <signal.h> //sigaction, sigprocmask, kill, sigset_t
#include <errno.h> //EINTR
#include <sys/wait.h> //wait, waitpid, WNOHANG
#define MAX_HIJOS 34
static pid_t hijos[MAX_HIJOS]; //para albergar los pids de todos los hijos
static pid_t pidMatriz; //pid de la matriz original

static int numeroHijos = 0; //para contar el numero de hijos que tienen
void manejarSigint(int sig);
void manejarSigterm(int sig);
void manejarSigchld(int sig);
void decrementarProceso(void);
int puedeCrearProceso(void);

//Hecho por Rodrigo Montero Cid y Raúl Pajares Leis

//Programa principal: valida los argumentos, prepara las senales y el fichero
//contador.txt y repite sin parar: cada proceso muere o intenta crear un hijo.
int main(int argc, char *argv[]){
    srand(time(NULL)); //inicializa la semilla
    char *velocidad="normal"; //velocidad por defecto

    //VERIFICACIONES DE LOS PARAMETROS ANTES DE EMPEZAR
    if(argc!=2&&argc!=3){ //1 o 2 argumentos
        fprintf(stderr, "Error, hemos recibido un numero de parametros inadecuado\n");
        return 1;
    }

    //COMPROBACIÓN DE NÚMEROS ENTEROS
    int i; 
    for(i=0; argv[1][i]!='\0'; i++){//solo se admiten digitos
        if(argv[1][i]<'0'||argv[1][i]>'9'||i>=3){
            fprintf(stderr, "Error, el numero maximo de procesos debe ser un entero entre 3 y 34\n");
            return 1;
        }
    }

    int n_max_procs=atoi(argv[1]); //el argumento a entero y comparamos que este en el rango
    if(n_max_procs<3||n_max_procs>34){
        fprintf(stderr, "Error, el numero maximo de procesos esta fuera del rango(3-34)\n");
        return 1;
    }
    if(argc==3){ //si se paso argumento de velocidad vemos cual metio y si no metio una de las dos lo echamos
        if(strcmp("normal", argv[2])&&strcmp("veloz", argv[2])){
            fprintf(stderr, "La velocidad introducida no es ni veloz ni normal\n");
            return 1;
        } 
        else{
            velocidad=argv[2]; //asignamos la vel pues fue correcta
        }
    }
    
    pidMatriz=getpid(); //guardamos pid de la matriz
    struct sigaction ss; //Struct para sigterm
        ss.sa_handler=manejarSigterm; //ponemos de handler la que hemos creado
        sigemptyset(&ss.sa_mask); //vacia la mascara de señales que bloquean durante la handler
        sigaddset(&ss.sa_mask, SIGTERM); //bloquea sigterm mientras se ejecuta la handler
        sigaddset(&ss.sa_mask, SIGINT); //bloquea sigint mientras se ejecuta la handler
        sigaddset(&ss.sa_mask, SIGCHLD); //bloquea sigchld mientras se ejecuta la handler
        ss.sa_flags=0; //sin banderas especiales
        sigaction(SIGTERM, &ss, NULL); //instala la handler para sigterm

    struct sigaction sigint; //struct para sigint
        sigint.sa_handler = manejarSigint; //ponemos de handler la que hemos creado
        sigemptyset(&sigint.sa_mask); //vacia la mascara de señales que bloquean
        sigaddset(&sigint.sa_mask, SIGTERM); //bloquea sigterm mientras se ejecuta la handler
        sigaddset(&sigint.sa_mask, SIGINT); //bloquea sigint mientras se ejecuta la handler
        sigaddset(&sigint.sa_mask, SIGCHLD); //bloquea sigchld mientras se ejecuta la handler
        sigint.sa_flags = 0; //sin banderas especiales
        sigaction(SIGINT, &sigint, NULL); //instala la handler para sigint
    
    struct sigaction saHijo; //struct para sigchld
        saHijo.sa_handler = manejarSigchld; //ponemos de handler la que hemos creado
        sigemptyset(&saHijo.sa_mask); //vacia la mascara de señales que bloquean
        sigaddset(&saHijo.sa_mask, SIGTERM); //bloquea sigterm mientras se ejecuta la handler
        sigaddset(&saHijo.sa_mask, SIGINT);//bloquea sigint mientras se ejecuta la handler
        sigaddset(&saHijo.sa_mask, SIGCHLD); //bloquea sigchld mientras se ejecuta la handler
        saHijo.sa_flags = 0; //sin banderas especiales
        sigaction(SIGCHLD, &saHijo, NULL); //instala la handler para sigchld

    sigset_t mascara; //creamos mascara para proteger secciones
        sigemptyset(&mascara); //iniccializamos la mascara vacia
        sigaddset(&mascara, SIGTERM); //añadimos sigterm a la lista a bloquear
        sigaddset(&mascara, SIGINT); //añadimos sigint a la lista a bloquear
        sigaddset(&mascara, SIGCHLD); //añadimos sigchild a la lista a bloquear

    //PREPARADOS DEL FICHERO Y DATOS DE LA MATRIZ
    int uno=1; //procesos vivos al principio
    char buffer[64]={0}; //lo inicializo entero a 0
    sprintf(buffer, "V(%d)\n", (int)getpid()); //formatear la impresion
    if(write(1, buffer, strlen(buffer))==-1){//imprimir
        perror("Error imprimiendo pid"); //si falla write hago perror
        exit(1);
    }
    int fd = open("contador.txt", O_RDWR | O_CREAT | O_TRUNC, 0644); //crea(o trunca) el fichero compartido, 0644 permisos, 6(dueño r&w), 4 (demás solo r)
    if(fd==-1){
        perror("No se ha podido abrir el fichero");
        exit(1);
    }
    if(write(fd, &n_max_procs, sizeof(int))==-1){//primero el maximo write necesita saber el numero de bytes
        perror("Error escribiendo el fichero");
        close(fd);
        exit(1);
    }
    if(write(fd, &uno, sizeof(int))==-1){//despues los procesos vivos(el contador)
        perror("Error escribiendo el fichero");
        close(fd);
        exit(1);
    }
    close(fd);//cierra el fichero al acabar
    //COMIENZO DEL TRABAJO CON LOS HIJOS
    while(1){ //bucle infinito
        if(!strcmp(velocidad,"normal")){ 
            int segundos=rand()%4+1; //en velocidad normal espera entre 1 y 4 segundoa
            while(segundos>0) segundos=sleep(segundos); //para evitar que al interrumpirla una señal duerma menos de lo establecido
        }

        if(getpid()!=pidMatriz&&(rand()%2!=0)){//si no soy la matriz padre ni coincide que quiero crear, entonces destruyo si sale impar (50% morir)
            kill(getpid(), SIGTERM); //se manda SIGTERM a si mismo
        }
        else{//o soy la matriz padre o me tocó crear proceso
            sigprocmask(SIG_BLOCK, &mascara, NULL); //bloqueamos las señales para que no interrumpan nada del proceso de creado
                if(puedeCrearProceso()){ 
                    pid_t pid=fork(); //crea un nuevo proceso hijo
                    if(pid==-1){ //no se puede crear un hijo
                        perror("No se ha podido crear ningun proceso");
                        decrementarProceso();
                    }
                    else if(pid==0){ //el codigo es del hijo
                        numeroHijos=0; //nace sin hijos
                        srand(time(NULL) ^ getpid()); //para cambiar el numero aleatorio
                        sprintf(buffer, "V(%d)\n", (int)getpid());
                            if(write(1, buffer, strlen(buffer))==-1){ //imprimimos que ha nacido
                                perror("Error imprimiendo pid");
                                exit(1);
                            }
                    }
                    else if(pid>0){ //el codigo es del padre pero tiene un nuevo hijo
                        hijos[numeroHijos]=pid;//metemos el pid de su hijo en el array de sus hijos
                        numeroHijos++;//ha tenido un nuevo hijo
                    }
                }
            sigprocmask(SIG_UNBLOCK, &mascara, NULL); //desbloqueamos las señales
        }
    }

    return 0;
}

//Resta 1 a los procesos vivos de contador.txt (un hijo ya ha muerto o el
//fork ha fallado). El fichero se bloquea con lockf mientras se modifica.
void decrementarProceso(void){ //resta 1 al contador de procesos vivos del fichero
    int procesosVivos;
    int maximo;
    int fd = open("contador.txt", O_RDWR);
    if(fd==-1) return;//como es void vuelvo sin hacer nada

    while (lockf(fd, F_LOCK, 0)==-1){ //BLOQUEO--------
        if (errno != EINTR){ //El error no ha sido por interrupcion
            perror("Error al bloquear");
            close(fd);
            return;
        }
    }
    if (read(fd, &maximo, sizeof(int)) == sizeof(int) && read(fd, &procesosVivos, sizeof(int)) == sizeof(int)){ //lee el maximo y los procesos vivos del fichero
        procesosVivos--;
        lseek(fd, sizeof(int), SEEK_SET);//el contador va despues del maximo
        if(write(fd, &procesosVivos, sizeof(int))==-1){//sobreescribe los vivos
            perror("Error escribiendo numero de procesos");
            exit(1);
        }
    }
    lseek(fd, 0, SEEK_SET); //contador al principio
    lockf(fd, F_ULOCK, 0);//DESBLOQUEO------
    close(fd);
}

//Mira si cabe otro proceso (vivos < maximo). Si cabe, suma 1 y devuelve 1;
//si no, devuelve 0. Con lockf evitamos pasarnos del maximo.
int puedeCrearProceso(void){ //vemos si cabe un proceso mas y le sumamos 1 al contador de procesos vivos
    int exito=0; //0 si no se puede crear y 1 si si se puede y hemos reservado(al reves que en c para que vaya en el if)
    int procesosVivos;
    int fd = open("contador.txt", O_RDWR);
    int maximo;
    if(fd==-1){
        return 0; //que en el if que ejecuto significa que no se puede
    }

    while (lockf(fd, F_LOCK, 0)==-1){ //BLOQUEO--------
        if (errno != EINTR) { //el error no es por una interrupcion
            perror("Error al bloquear");
            close(fd);
            return 0;
        }
    }

    if(read(fd, &maximo, sizeof(int))==sizeof(int) && read(fd, &procesosVivos, sizeof(int))==sizeof(int)){ //lee maximo y procesos vivos
        if(procesosVivos<maximo){
            procesosVivos++;
            lseek(fd, sizeof(int), SEEK_SET); //contador despues del maximo
            if(write(fd, &procesosVivos, sizeof(int))==sizeof(int)){ //escribe el nuevo numero de procesos vivos
                exito=1;
            }
        }
    }

    lseek(fd, 0, SEEK_SET); //puntero al principio
    lockf(fd, F_ULOCK, 0);//DESBLOQUEO------
    close(fd);
    return exito;

}

//SIGTERM: el proceso manda SIGTERM a sus hijos, espera a que mueran,
//imprime M(pid) y sale. En la matriz actua como CTRL-C (manejarSigint).
void manejarSigterm(int sig){ //mata los hijos, espera y mata al proceso actual
    int estado;
    int i;

    if(getpid()==pidMatriz){//si la matriz recibe sigterm
        manejarSigint(sig); //cierra como si ejecutasemos ctrl+c
        return;
    }

    (void)sig; //casting para el gcc de encina; evita el aviso de parametro sin usar
    for(i=0; i<numeroHijos;i++){ //recorre los hijos vivos
        kill(hijos[i], SIGTERM); //les manda sigterm
    }

    while(numeroHijos>0){ //espera mientras sus hijos esten vivos
        pid_t p=wait(&estado); //bloquea hasta morir cualquier hijo
        if(p==-1){ //si wait devuelve error
            if(errno==EINTR){ //si ha sido interrumpido por una señal
                continue; //reintentamos while
            }
            break; //no quedan hijos o le da otro error sale
        }
        decrementarProceso();
        numeroHijos--;
    }

    char buffer[64]={0};
    sprintf(buffer, "M(%d)\n", (int)getpid()); //anunciamos la muerte del proceso
    write(1, buffer, strlen(buffer));
    exit(0);

}

//CTRL-C (solo actua la matriz): como SIGTERM, y ademas borra contador.txt
//e imprime M(pid) y "Programa acabado correctamente".
void manejarSigint(int sig){ //maneja ctr+c en la matriz
    int estado;
    int i;
    (void)sig;  //casting para el gcc de encina; evita el aviso de parametro sin usar

    if (getpid() == pidMatriz){ //vemos si el proceso es la matriz
        for(i=0; i<numeroHijos; i++){
            kill(hijos[i], SIGTERM); //mandamos sigterm a todos los hijos
        }

        while(numeroHijos>0){
            pid_t p=wait(&estado); //bloquea hasta morir cualquier hijo
            if(p==-1){ //si wait devuelve error
                if(errno==EINTR){ //si ha sido interrumpido por una señal
                    continue; //reintentamos while
                }
                break; //no quedan hijos o le da otro error sale
            }

            decrementarProceso();
            numeroHijos--;
        }

        unlink("contador.txt"); //elimina contador.txt
        char buffer[64];
        sprintf(buffer, "M(%d)\n", (int)getpid());//anunciamos la muerte del padre
        write(1, buffer, strlen(buffer));
        write(1, "Programa acabado correctamente\n", strlen("Programa acabado correctamente\n"));
        exit(0);
    }
}

//SIGCHLD: recoge con waitpid los hijos ya muertos (sin esperar), los quita
//de hijos[] y descuenta cada uno del contador.
void manejarSigchld(int sig){ //recoge hijos que mueren durante la ejecucion normal
    int estado;
    pid_t pid;
    int i;
    (void)sig; //casting para el gcc de encina; evita el aviso de parametro sin usar

    while ((pid=waitpid(-1, &estado, WNOHANG))>0){ //recoge sin bloquear todos los hijos ya terminados
        for (i=0;i<numeroHijos;i++){ //busca el pid en el array
            if (hijos[i]==pid){ //lo encuentra
                hijos[i]=hijos[numeroHijos - 1]; //rellena el hueco con el ultimo pid del array
                numeroHijos--; //le baja el tamaño al array
                break;
            }
        }
        decrementarProceso();
    }
}
