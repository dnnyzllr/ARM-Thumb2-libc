/*
 * This is a C implementation of malloc( ) and free( ), based on the buddy
 * memory allocation algorithm. 
 */
#include <stdio.h> // printf

/*
 * The following global variables are used to simulate memory allocation
 * Cortex-M's SRAM space.
 */
// Heap
char array[0x8000];            // simulate SRAM: 0x2000.0000 - 0x2000.7FFF
int heap_top   = 0x20001000;   // the top of heap space
int heap_bot   = 0x20004FE0;   // the address of the last 32B in heap
int max_size   = 0x00004000;   // maximum allocation: 16KB = 2^14
int min_size   = 0x00000020;   // minimum allocation: 32B = 2^5

// Memory Control Block: 2^10B = 1KB space
int mcb_top    = 0x20006800;   // the top of MCB
int mcb_bot    = 0x20006BFE;   // the address of the last MCB entry
int mcb_ent_sz = 0x00000002;   // 2B per MCB entry
int mcb_total  = 512;          // # MCB entries: 2^9 = 512 entries

/*
 * Convert a Cortex SRAM address to the corresponding array index.
 * @param  sram_addr address of Cortex-M's SRAM space starting at 0x20000000.
 * @return array index.
 */
int m2a( int sram_addr ) {
  int index = sram_addr - 0x20000000;
  // printf( "m2a: sram_addr = %x array_index = %d\n", sram_addr, index );
  return index;
}

/*
 * Reverse an array index back to the corresponding Cortex SRAM address.
 * @param  array index.
 * @return the corresponding Cortex-M's SRAM address in an integer.
 */ 
int a2m( int array_index ) {
  return array_index + 0x20000000;
}

/*
 * In case if you want to print out, all array elements that correspond
 * to MCB: 0x2006800 - 0x20006C00.
 */
void printArray( ) {
  printf( "memroy ............................\n" );
  for ( int i = 0; i < 0x8000; i+=4 )
    if ( a2m( i ) >= 0x20006800 ) 
	 printf( "%x = %x(%d)\n",
		 a2m( i ), *(int *)&array[i], *(int *)&array[i] ); 
}

// little helpers so we're not writing *(short *)&array[...] everywhere
static int mcb_get( int mcb_addr ) {
  return *(unsigned short *)&array[ m2a( mcb_addr ) ];
}

static void mcb_set( int mcb_addr, int value ) {
  *(unsigned short *)&array[ m2a( mcb_addr ) ] = (unsigned short)value;
}

/*
 * _ralloc is _kalloc's helper function that is recursively called to
 * allocate a requested space, using the buddy memory allocaiton algorithm.
 * Implement it by yourself in step 1.
 *
 * @param  size  the size of a requested memory space
 * @param  left  the address of the left boundary of MCB entries to examine
 * @param  right the address of the right boundary of MCB entries to examine
 * @return the address of Cortex-M's SRAM space. While the computation is
 *         made in integers, cast it to (void *). The gcc compiler gives
 *         a warning sign:
                cast to 'void *' from smaller integer type 'int'
 *         Simply ignore it.
 */
// how this works: mcb[left] tells us what's going on in this span
//   same size as the span -> it's one block, either take it or split it
//   smaller than the span -> it's already split, look left then right
// heap.s does the exact same steps so keep the two in sync
void *_ralloc( int size, int left, int right ) {
  int entire = right - left + mcb_ent_sz;   // span in mcb bytes
  int half = entire / 2;
  int midpoint = left + half;
  int act_entire_size = entire * 16;        // span in heap bytes
  int act_half_size = half * 16;
  int header = mcb_get( left );
  int header_size = header & 0xFFF0;

  if ( header_size == act_entire_size ) {
    // whole span is one block
    if ( header & 0x01 )
      return NULL;                          // already taken
    if ( size > act_half_size ) {
      // wont fit in half so just take the whole thing
      mcb_set( left, act_entire_size | 0x01 );
      return (void *)( heap_top + ( left - mcb_top ) * 16 );
    }
    // too big for what we need, cut it in half and go left
    // (left half is free now so this can't fail)
    mcb_set( left, act_half_size );
    mcb_set( midpoint, act_half_size );
    return _ralloc( size, left, midpoint - mcb_ent_sz );
  }

  if ( header_size == 0 || header_size > act_entire_size )
    return NULL;                            // not actually the start of a block

  // already split, so it has to fit in one of the halves
  // note: don't touch mcb[midpoint] here, the right half might be split
  // up with stuff still in use (old version overwrote it, that was the bug)
  if ( size > act_half_size )
    return NULL;
  void *heap_addr = _ralloc( size, left, midpoint - mcb_ent_sz );
  if ( heap_addr != NULL )
    return heap_addr;
  return _ralloc( size, midpoint, right );
}

/*
 * _rfree is _kfree's helper function that is recursively called to
 * deallocate a space, using the buddy memory allocaiton algorithm.
 * Implement it by yourself in step 1.
 *
 * @param  mcb_addr that corresponds to a SRAM space to deallocate
 * @return the same as the mcb_addr argument in success, otherwise 0.
 */
// clears the used bit then tries to merge with the buddy, and keeps going
// up as long as it can. returns where we ended up (or 0 if no block here)
int _rfree( int mcb_addr ) {
  int my_size = mcb_get( mcb_addr ) & 0xFFF0;
  if ( my_size == 0 )
    return 0;                               // nothing here, dont divide by 0

  mcb_set( mcb_addr, my_size );             // clear the used bit
  if ( my_size >= max_size )
    return mcb_addr;                        // whole heap, nobody to merge with

  // buddy is just my offset with the size bit flipped
  int mcb_offset = mcb_addr - mcb_top;
  int mcb_chunk = my_size / 16;             // size in mcb bytes
  int buddy = mcb_top + ( mcb_offset ^ mcb_chunk );

  if ( mcb_get( buddy ) != my_size )
    return mcb_addr;                        // buddy is used, split, or different size

  // merge into whichever one is lower and zero the other
  int lower = ( buddy < mcb_addr ) ? buddy : mcb_addr;
  int upper = ( buddy < mcb_addr ) ? mcb_addr : buddy;
  mcb_set( upper, 0 );
  mcb_set( lower, my_size * 2 );
  return _rfree( lower );
}

/*
 * Initializes MCB entries. In step 2's assembly coding, this routine must
 * be called from Reset_Handler in startup_TM4C129.s before you invoke
 * driver.c's main( ).
 */
void _kinit( ) {
  // Zeroing the heap space: no need to implement in step 2's assembly code.
  for ( int i = 0x20001000; i < 0x20005000; i++ )
    array[ m2a( i ) ] = 0;

  // Initializing MCB: you need to implement in step 2's assembly code.
  mcb_set( mcb_top, max_size );
  // starts at entry 1 now, the old loop started at 0x20006804 and skipped it
  for ( int i = mcb_top + mcb_ent_sz; i <= mcb_bot; i += mcb_ent_sz )
    mcb_set( i, 0 );
}

/*
 * Step 2 should call _kalloc from SVC_Handler.
 *
 * @param  the size of a requested memory space
 * @return a pointer to the allocated space
 */
void *_kalloc( int size ) {
  if ( size > max_size )
    return NULL;                            // bigger than the whole heap
  size = ( size < min_size ) ? min_size : size; // minimum 32 bytes
  return _ralloc( size, mcb_top, mcb_bot );
}

/*
 * Step 2 should call _kfree from SVC_Handler.
 *
 * @param  a pointer to the memory space to be deallocated.
 * @return the address of this deallocated space.
 */
// returns null and leaves the mcb alone if ptr is null, outside the heap,
// not on a 32 byte boundary, or isn't an in use block (double free etc)
void *_kfree( void *ptr ) {
  int addr = (int )(long)ptr;

  // validate the address
  if ( addr < heap_top || addr > heap_bot || ( addr - heap_top ) % min_size != 0 )
    return NULL;

  // compute the mcb address corresponding to the addr to be deleted
  int mcb_addr = mcb_top + ( addr - heap_top ) / 16;

  // has to be the start of a block that's actually in use
  if ( ( mcb_get( mcb_addr ) & 0x01 ) == 0 )
    return NULL;

  if ( _rfree( mcb_addr ) == 0 )
    return NULL;
  return ptr;
}

/*
 * _malloc should be implemented in stdlib.s in step 2.
 * _kalloc must be invoked through SVC in step 2.
 *
 * @param  the size of a requested memory space
 * @return a pointer to the allocated space
 */
void *_malloc( int size ) {
  static int init = 0;
  if ( init == 0 ) {
    init = 1;
    _kinit( ); // In step 2, you will call _kinit from Reset_Handler 
  }
  return _kalloc( size );
}

/*
 * _free should be implemented in stdlib.s in step 2.
 * _kfree must be invoked through SVC in step 2.
 *
 * @param  a pointer to the memory space to be deallocated.
 * @return the address of this deallocated space.
 */
void *_free( void *ptr ) {
  return _kfree( ptr );
}
