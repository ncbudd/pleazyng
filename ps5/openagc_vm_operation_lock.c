#include "openagc/pleazyng_vm_operation_lock.h"

#include <pthread.h>
#include <stdlib.h>

static pthread_mutex_t pleazyng_vm_operation_mutex = PTHREAD_MUTEX_INITIALIZER;

void kernel_vm_operation_lock(void)
{
    if (pthread_mutex_lock(&pleazyng_vm_operation_mutex) != 0)
        abort();
}

void kernel_vm_operation_unlock(void)
{
    if (pthread_mutex_unlock(&pleazyng_vm_operation_mutex) != 0)
        abort();
}
