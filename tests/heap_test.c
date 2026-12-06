// tests for linux/heap.c
// run from the repo root:
//   gcc -w linux/heap.c tests/heap_test.c -o heap_test && ./heap_test
// checks the driver steps against docs/expected_mcb.md, a bunch of edge
// cases, and a lot of random alloc/free with the mcb checked every call
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

extern char array[];
extern void _kinit( );
extern void *_kalloc( int size );
extern void *_kfree( void *ptr );

#define HEAP_TOP 0x20001000
#define MCB_TOP  0x20006800
#define ENTRIES  512

static int failures = 0;
static int checks = 0;

static unsigned short mcb( int i ) {
  return *(unsigned short *)&array[ MCB_TOP - 0x20000000 + 2 * i ];
}

#define CHECK( cond, ... ) do { checks++; if ( !( cond ) ) { \
  failures++; printf( "FAIL %s:%d: ", __FILE__, __LINE__ ); \
  printf( __VA_ARGS__ ); printf( "\n" ); } } while ( 0 )

static int p2i( void *p ) { return ( (int)(long)p - HEAP_TOP ) / 32; }

// walks the mcb and makes sure it makes sense: blocks cover the heap with
// no gaps, sizes are powers of 2 and lined up, entries inside a block are 0,
// and there's never two free buddies sitting next to each other unmerged
static int mcb_valid( const char *ctx ) {
  int i = 0;
  while ( i < ENTRIES ) {
    unsigned short e = mcb( i );
    int size = e & 0xFFF0;
    if ( e == 0x4000 && i == 0 ) size = 0x4000;
    if ( size == 0 || ( size & ( size - 1 ) ) || size < 32 || size > 0x4000 ||
         ( e & 0x000E ) ) {
      printf( "  [%s] bad header mcb[%d]=0x%04x\n", ctx, i, e );
      return 0;
    }
    int span = size / 32;
    if ( i % span ) {
      printf( "  [%s] misaligned block mcb[%d]=0x%04x\n", ctx, i, e );
      return 0;
    }
    for ( int j = i + 1; j < i + span; j++ )
      if ( mcb( j ) != 0 ) {
        printf( "  [%s] nonzero interior mcb[%d]=0x%04x inside mcb[%d]=0x%04x\n",
                ctx, j, mcb( j ), i, e );
        return 0;
      }
    if ( !( e & 1 ) && size < 0x4000 ) {
      int b = i ^ span;
      if ( b >= 0 && b < ENTRIES && mcb( b ) == size ) {
        printf( "  [%s] unmerged free buddies mcb[%d] and mcb[%d] (0x%04x)\n",
                ctx, i, b, e );
        return 0;
      }
    }
    i += span;
  }
  return i == ENTRIES;
}

static int is_fresh( ) {
  if ( mcb( 0 ) != 0x4000 ) return 0;
  for ( int i = 1; i < ENTRIES; i++ ) if ( mcb( i ) ) return 0;
  return 1;
}

// biggest free block right now, in bytes
static int largest_free( ) {
  int best = 0, i = 0;
  while ( i < ENTRIES ) {
    unsigned short e = mcb( i );
    int size = e & 0xFFF0; if ( size == 0 ) return -1;
    if ( !( e & 1 ) && size > best ) best = size;
    i += size / 32;
  }
  return best;
}

static int round_up( int n ) { int s = 32; while ( s < n ) s <<= 1; return s; }

static void test_driver_sequence( ) {
  _kinit( );
  CHECK( is_fresh( ), "kinit not fresh" );
  void *m1 = _kalloc( 1024 );
  CHECK( (long)m1 == 0x20001000, "mem1=%p", m1 );
  CHECK( mcb(0)==0x0401 && mcb(32)==0x0400 && mcb(64)==0x0800 &&
         mcb(128)==0x1000 && mcb(256)==0x2000, "after mem1" );
  void *m2 = _kalloc( 1024 );
  CHECK( (long)m2 == 0x20001400 && mcb(32)==0x0401, "mem2=%p", m2 );
  void *m3 = _kalloc( 8192 );
  CHECK( (long)m3 == 0x20003000 && mcb(256)==0x2001, "mem3=%p", m3 );
  void *m4 = _kalloc( 4096 );
  CHECK( (long)m4 == 0x20002000 && mcb(128)==0x1001, "mem4=%p", m4 );
  void *m5 = _kalloc( 512 );
  CHECK( (long)m5 == 0x20001800 && mcb(64)==0x0201 && mcb(80)==0x0200 &&
         mcb(96)==0x0400, "mem5=%p", m5 );
  void *m6 = _kalloc( 1024 );
  CHECK( (long)m6 == 0x20001C00 && mcb(96)==0x0401, "mem6=%p", m6 );
  void *m7 = _kalloc( 512 );
  CHECK( (long)m7 == 0x20001A00 && mcb(80)==0x0201, "mem7=%p", m7 );
  CHECK( mcb_valid( "after mem7" ), "invariants" );

  _kfree( m6 ); CHECK( mcb(96)==0x0400, "free mem6" );
  _kfree( m5 ); CHECK( mcb(64)==0x0200, "free mem5" );
  _kfree( m1 ); CHECK( mcb(0)==0x0400, "free mem1" );
  _kfree( m7 ); CHECK( mcb(64)==0x0800 && mcb(80)==0 && mcb(96)==0, "free mem7" );
  _kfree( m2 ); CHECK( mcb(0)==0x1000 && mcb(32)==0 && mcb(64)==0, "free mem2" );
  CHECK( mcb_valid( "after free mem2" ), "invariants" );

  void *m8 = _kalloc( 4096 );
  CHECK( (long)m8 == 0x20001000 && mcb(0)==0x1001, "mem8=%p", m8 );
  _kfree( m4 ); CHECK( mcb(128)==0x1000, "free mem4" );
  _kfree( m3 ); CHECK( mcb(256)==0x2000, "free mem3" );
  _kfree( m8 ); CHECK( is_fresh( ), "free mem8 -> root 0x4000" );

  // same thing the alarm loops do, tiny alloc/free over and over
  int *alarmed = _kalloc( 4 );
  CHECK( (long)alarmed == 0x20001000 && mcb(0)==0x0021, "alarmed=%p", alarmed );
  for ( int k = 0; k < 1000; k++ ) {
    void *m9 = _kalloc( 4 );
    if ( (long)m9 != 0x20001020 ) { CHECK( 0, "mem9=%p at %d", m9, k ); break; }
    _kfree( m9 );
  }
  CHECK( mcb_valid( "alarm loop" ), "invariants" );
  _kfree( alarmed );
  CHECK( is_fresh( ), "after alarm loop" );
}

// the 4k/8k example we're using for the write-up diagram
static void test_handoff_example( ) {
  _kinit( );
  void *a = _kalloc( 4096 );
  CHECK( mcb(0)==0x1001 && mcb(128)==0x1000 && mcb(256)==0x2000, "4K split" );
  void *b = _kalloc( 8192 );
  CHECK( mcb(256)==0x2001 && (long)b == 0x20003000, "8K" );
  _kfree( a );
  CHECK( mcb(0)==0x2000 && mcb(128)==0 && mcb(256)==0x2001, "4K merge, 8K blocks" );
  _kfree( b );
  CHECK( is_fresh( ), "all freed" );
}

static void test_sizes( ) {
  _kinit( );
  void *p = _kalloc( 4 );
  CHECK( (long)p == HEAP_TOP && mcb(0) == 0x0021, "4B -> 32B" );
  _kfree( p ); CHECK( is_fresh( ), "free 4B" );

  p = _kalloc( 0 );
  CHECK( (long)p == HEAP_TOP && mcb(0) == 0x0021, "0B -> 32B (starter behavior)" );
  _kfree( p );

  p = _kalloc( 33 );
  CHECK( (long)p == HEAP_TOP && mcb(0) == 0x0041, "33B -> 64B, got 0x%04x", mcb(0) );
  _kfree( p );

  p = _kalloc( 1000 );
  CHECK( mcb(0) == 0x0401, "1000B -> 1KB" );
  _kfree( p );

  p = _kalloc( 0x4000 );
  CHECK( (long)p == HEAP_TOP && mcb(0) == 0x4001, "full heap" );
  CHECK( _kalloc( 32 ) == NULL, "alloc while full" );
  _kfree( p ); CHECK( is_fresh( ), "free full heap" );

  CHECK( _kalloc( 0x4001 ) == NULL, "above capacity" );
  CHECK( is_fresh( ), "failed big alloc left heap untouched" );
  CHECK( _kalloc( -5 ) != NULL || 1, "negative size does not crash" );
}

static void test_exhaustion( ) {
  _kinit( );
  void *ptrs[ ENTRIES ];
  for ( int i = 0; i < ENTRIES; i++ ) {
    ptrs[i] = _kalloc( 32 );
    if ( (long)ptrs[i] != HEAP_TOP + 32 * i ) {
      CHECK( 0, "32B #%d = %p", i, ptrs[i] ); return;
    }
  }
  CHECK( _kalloc( 32 ) == NULL, "513th 32B alloc should fail" );
  CHECK( mcb_valid( "exhausted" ), "invariants" );
  // free the odd ones first then the evens, so right side frees go first
  for ( int i = 1; i < ENTRIES; i += 2 ) _kfree( ptrs[i] );
  CHECK( mcb_valid( "odd freed" ), "invariants" );
  CHECK( _kalloc( 64 ) == NULL, "no 64B space while evens held" );
  for ( int i = 0; i < ENTRIES; i += 2 ) _kfree( ptrs[i] );
  CHECK( is_fresh( ), "exhaustion: all merged" );
  CHECK( (long)_kalloc( 0x4000 ) == HEAP_TOP, "full alloc after merges" );
}

// this is the case that broke the old heap.c: left half free, right half
// split with something still in use. allocating on the left used to
// overwrite the right half's header and hand out memory that was taken
static void test_split_preserved( ) {
  _kinit( );
  void *a = _kalloc( 1024 );   /* [0]  */
  void *b = _kalloc( 512 );    /* [32] */
  void *c = _kalloc( 512 );    /* [48] */
  _kfree( b );                 /* [32]=0x0200 free, [48] live */
  _kfree( a );                 /* [0]=0x0400 free, no merge */
  CHECK( mcb(0)==0x0400 && mcb(32)==0x0200 && mcb(48)==0x0201, "setup" );
  void *d = _kalloc( 1024 );
  CHECK( (long)d == HEAP_TOP, "d=%p", d );
  CHECK( mcb(32) == 0x0200 && mcb(48) == 0x0201,
         "split right half rewritten: mcb[32]=0x%04x mcb[48]=0x%04x", mcb(32), mcb(48) );
  CHECK( mcb_valid( "split preserved" ), "invariants" );
  void *e = _kalloc( 1024 );
  CHECK( e == NULL || (long)e >= 0x20001800,
         "1KB alloc overlaps live block c at %p: got %p", c, e );
}

static void test_free_edge_cases( ) {
  _kinit( );
  CHECK( _kfree( NULL ) == NULL, "free(NULL)" );
  CHECK( is_fresh( ), "free(NULL) no-op" );
  CHECK( _kfree( (void *)0x20000000 ) == NULL && is_fresh( ), "below heap" );
  CHECK( _kfree( (void *)0x20005000 ) == NULL && is_fresh( ), "above heap" );

  void *a = _kalloc( 64 );
  void *b = _kalloc( 64 );
  CHECK( _kfree( (char *)a + 32 ) == NULL, "interior pointer rejected" );
  CHECK( mcb_valid( "interior free" ) && mcb(0) == 0x0041, "interior free no-op" );
  CHECK( _kfree( (char *)a + 4 ) == NULL, "misaligned pointer rejected" );
  CHECK( mcb(0) == 0x0041, "misaligned free no-op" );

  CHECK( _kfree( a ) == a, "free a returns ptr" );
  CHECK( _kfree( a ) == NULL, "double free rejected" );
  CHECK( mcb_valid( "double free" ), "invariants" );
  _kfree( b );
  CHECK( is_fresh( ), "a,b merged to root" );
  CHECK( _kfree( b ) == NULL && is_fresh( ), "double free after merge (retired header)" );
  void *r = _kalloc( 0x4000 );
  CHECK( _kfree( r ) == r && is_fresh( ), "free of 16KB root returns ptr" );
}

static void test_random( unsigned seed, int steps ) {
  srand( seed );
  _kinit( );
  struct { long p; int sz; } live[ ENTRIES ];
  int n = 0;
  for ( int s = 0; s < steps; s++ ) {
    if ( n > 0 && ( rand( ) % 2 ) ) {
      int k = rand( ) % n;
      void *r = _kfree( (void *)live[k].p );
      if ( r != (void *)live[k].p ) { CHECK( 0, "seed %u step %d free %lx -> %p", seed, s, live[k].p, r ); return; }
      live[k] = live[--n];
    } else {
      int req = 1 + rand( ) % ( ( rand( ) % 4 == 0 ) ? 16384 : 2048 );
      int want = round_up( req );
      int fits = largest_free( ) >= want;
      void *p = _kalloc( req );
      if ( !p ) {
        if ( fits ) { CHECK( 0, "seed %u step %d alloc %d failed with space", seed, s, req ); return; }
      } else {
        long a = (long)p;
        int ok = !fits ? 0 : ( a >= HEAP_TOP && a + want <= 0x20005000 && ( a - HEAP_TOP ) % want == 0
                              && mcb( p2i( p ) ) == ( want | 1 ) );
        for ( int k = 0; ok && k < n; k++ )
          if ( a < live[k].p + live[k].sz && live[k].p < a + want ) ok = 0;
        if ( !ok ) { CHECK( 0, "seed %u step %d alloc %d -> %p bad/overlap", seed, s, req, p ); return; }
        live[n].p = a; live[n].sz = want; n++;
      }
    }
    if ( !mcb_valid( "random" ) ) { CHECK( 0, "seed %u step %d invariants", seed, s ); return; }
  }
  while ( n > 0 ) _kfree( (void *)live[--n].p );
  CHECK( is_fresh( ), "seed %u: root restored", seed );
}

int main( ) {
  setvbuf( stdout, NULL, _IONBF, 0 );
  test_driver_sequence( );
  test_handoff_example( );
  test_sizes( );
  test_exhaustion( );
  test_split_preserved( );
  test_free_edge_cases( );
  for ( unsigned seed = 1; seed <= 200; seed++ ) test_random( seed, 2000 );
  printf( "%d checks, %d failures\n", checks, failures );
  return failures != 0;
}
