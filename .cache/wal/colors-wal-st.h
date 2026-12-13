const char *colorname[] = {

  /* 8 normal colors */
  [0] = "#0c0e0a", /* black   */
  [1] = "#E2181C", /* red     */
  [2] = "#DD1920", /* green   */
  [3] = "#E81424", /* yellow  */
  [4] = "#E3332D", /* blue    */
  [5] = "#994C37", /* magenta */
  [6] = "#BE5943", /* cyan    */
  [7] = "#e4aa9f", /* white   */

  /* 8 bright colors */
  [8]  = "#9f766f",  /* black   */
  [9]  = "#E2181C",  /* red     */
  [10] = "#DD1920", /* green   */
  [11] = "#E81424", /* yellow  */
  [12] = "#E3332D", /* blue    */
  [13] = "#994C37", /* magenta */
  [14] = "#BE5943", /* cyan    */
  [15] = "#e4aa9f", /* white   */

  /* special colors */
  [256] = "#0c0e0a", /* background */
  [257] = "#e4aa9f", /* foreground */
  [258] = "#e4aa9f",     /* cursor */
};

/* Default colors (colorname index)
 * foreground, background, cursor */
 unsigned int defaultbg = 0;
 unsigned int defaultfg = 257;
 unsigned int defaultcs = 258;
 unsigned int defaultrcs= 258;
