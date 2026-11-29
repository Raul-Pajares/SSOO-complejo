/* Comprueba si SIGCHLD interrumpe sleep. Uso: ./prueba_sleep con|sin */
#include <stdio.h>
#include <string.h>
#include <signal.h>
#include <time.h>
#include <unistd.h>
#include <sys/types.h>
#include <sys/wait.h>

static void nonada(int s)
{
    (void) s;
}

int main(int argc, char *argv[])
{
    struct sigaction sa;
    unsigned int resto;
    time_t antes;

    if (argc == 2 && strcmp(argv[1], "con") == 0)
    {
        sa.sa_handler = nonada;         /* Manejadora de SIGCHLD, como en crisis */
        sigemptyset(&sa.sa_mask);
        sa.sa_flags = 0;
        sigaction(SIGCHLD, &sa, NULL);
    }

    if (fork() == 0)
    {
        sleep(1);                       /* El hijo muere al segundo. */
        return 0;
    }

    antes = time(NULL);
    resto = sleep(4);                   /* El padre quiere dormir 4 s. */
    printf("%s manejadora: sleep(4) devolvio %u y durmio unos %ld s\n",
           argc == 2 ? argv[1] : "?", resto, (long) (time(NULL) - antes));
    wait(NULL);
    return 0;
}
