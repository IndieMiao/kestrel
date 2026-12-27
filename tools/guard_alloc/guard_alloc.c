// KES-C-117 debugging aid (not built or run by tools/check.py): an LD_PRELOAD allocator for Linux
// whose blocks of at least GUARD_MIN bytes (env, default 256 KiB) end right at a PROT_NONE page,
// as Android's scudo allocator ends its large ("secondary") blocks, so a read one byte past such
// a block faults on the desktop too. GUARD_LOG=1 prints each guarded block.
//   gcc -O2 -shared -fPIC -o "$TMPDIR/guard_alloc.so" tools/guard_alloc/guard_alloc.c -ldl -lpthread
//   LD_PRELOAD="$TMPDIR/guard_alloc.so" "$GODOT_BIN" --headless --path game --script res://tests/c117_live_wrap.gd -- dungeon_01
// Only malloc / free / realloc are replaced (calloc and aligned allocations go to libc unguarded).
#define _GNU_SOURCE
#include <dlfcn.h>
#include <sys/mman.h>
#include <stdint.h>
#include <string.h>
#include <stdlib.h>
#include <stdio.h>
#include <unistd.h>
#include <pthread.h>
#include <malloc.h>
#define NT (1<<16)
typedef struct { void *p; void *map; size_t maplen; size_t size; } A;
static A tab[NT]; static int live; static pthread_mutex_t mu = PTHREAD_MUTEX_INITIALIZER;
static void *(*rmalloc)(size_t); static void (*rfree)(void*); static void *(*rrealloc)(void*,size_t);
static size_t gmin_v;
static void init(void){ if(!rmalloc){ rmalloc=dlsym(RTLD_NEXT,"malloc"); rfree=dlsym(RTLD_NEXT,"free"); rrealloc=dlsym(RTLD_NEXT,"realloc"); char*e=getenv("GUARD_MIN"); gmin_v=e?strtoul(e,0,10):256*1024; } }
static unsigned h(void*p){ uintptr_t x=(uintptr_t)p; x^=x>>17; x*=0x9E3779B97F4A7C15ULL; return (unsigned)(x>>40)&(NT-1); }
static A *find(void *p){ if(!p) return 0; unsigned i=h(p); for(int k=0;k<NT;k++,i=(i+1)&(NT-1)){ if(tab[i].p==p) return &tab[i]; if(!tab[i].map) return 0; } return 0; }
static void *gal(size_t n){ size_t pg=sysconf(_SC_PAGESIZE); size_t body=(n+pg-1)/pg*pg; size_t len=body+pg;
  char *m=mmap(0,len,PROT_READ|PROT_WRITE,MAP_PRIVATE|MAP_ANONYMOUS,-1,0); if(m==MAP_FAILED) return 0;
  mprotect(m+body,pg,PROT_NONE); char *p=m+body-((n+15)/16*16);
  if(getenv("GUARD_LOG")){char b[128];int k=snprintf(b,128,"guard alloc %zu at %p..%p\n",n,p,p+n);if(write(2,b,k)){}}
  pthread_mutex_lock(&mu); unsigned i=h(p); while(tab[i].p) i=(i+1)&(NT-1); tab[i]=(A){p,m,len,n}; live++; pthread_mutex_unlock(&mu); return p; }
void *malloc(size_t n){ init(); if(n>=gmin_v) return gal(n); return rmalloc(n); }
void free(void *p){ init(); if(!p) return; if(__atomic_load_n(&live,__ATOMIC_RELAXED)){ pthread_mutex_lock(&mu); A *a=find(p); if(a){ void*m=a->map; size_t l=a->maplen; a->p=0; /* keep map as tombstone */ a->map=(void*)1; live--; pthread_mutex_unlock(&mu); munmap(m,l); return;} pthread_mutex_unlock(&mu);} rfree(p); }
void *realloc(void *p,size_t n){ init(); A *a=0; size_t old=0; if(p&&__atomic_load_n(&live,__ATOMIC_RELAXED)){ pthread_mutex_lock(&mu); a=find(p); old=a?a->size:0; pthread_mutex_unlock(&mu);}
  if(!a && n<gmin_v) return rrealloc(p,n);
  void *q=malloc(n); if(!q) return 0; if(p){ size_t c=a?old:malloc_usable_size(p); if(c>n) c=n; memcpy(q,p,c); free(p);} return q; }
