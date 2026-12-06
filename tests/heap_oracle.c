// reads ops from stdin, runs them on heap.c, and prints the result plus
// every nonzero mcb entry after each one. heap_s_test.py does the same ops
// on heap.s and checks the output matches line for line
//   i         -> _kinit( )
//   a <size>  -> _kalloc( size )
//   f <addr>  -> _kfree( addr )   (addr in hex)
#include <stdio.h>

extern char array[];
extern void _kinit( );
extern void *_kalloc( int size );
extern void *_kfree( void *ptr );

int main( ) {
  char op;
  long v;
  while ( scanf( " %c", &op ) == 1 ) {
    long res = 0;
    if ( op == 'i' ) _kinit( );
    else if ( op == 'a' && scanf( "%ld", &v ) == 1 ) res = (long)_kalloc( (int)v );
    else if ( op == 'f' && scanf( "%lx", &v ) == 1 ) res = (long)_kfree( (void *)v );
    printf( "%lx", res & 0xFFFFFFFFL );
    for ( int i = 0; i < 512; i++ ) {
      unsigned short e = *(unsigned short *)&array[ 0x6800 + 2 * i ];
      if ( e ) printf( " %d:%x", i, e );
    }
    printf( "\n" );
  }
  return 0;
}
