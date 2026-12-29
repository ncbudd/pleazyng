/*
 * OpenAGC expects these helpers around PS5 virtual-memory operations. The
 * pinned public payload SDK does not export them, so the Pleazyng integration
 * provides one process-wide POSIX mutex instead of an unavailable kernel API.
 */
#pragma once

void kernel_vm_operation_lock(void);
void kernel_vm_operation_unlock(void);
