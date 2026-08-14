const char *colorname[] = {

  /* 8 normal colors */
  [0] = "#101315", /* black   */
  [1] = "#A29368", /* red     */
  [2] = "#2C668D", /* green   */
  [3] = "#60728A", /* yellow  */
  [4] = "#9D6492", /* blue    */
  [5] = "#668E9E", /* magenta */
  [6] = "#49A4C7", /* cyan    */
  [7] = "#c4c8c7", /* white   */

  /* 8 bright colors */
  [8]  = "#898c8b",  /* black   */
  [9]  = "#A29368",  /* red     */
  [10] = "#2C668D", /* green   */
  [11] = "#60728A", /* yellow  */
  [12] = "#9D6492", /* blue    */
  [13] = "#668E9E", /* magenta */
  [14] = "#49A4C7", /* cyan    */
  [15] = "#c4c8c7", /* white   */

  /* special colors */
  [256] = "#101315", /* background */
  [257] = "#c4c8c7", /* foreground */
  [258] = "#c4c8c7",     /* cursor */
};

/* Default colors (colorname index)
 * foreground, background, cursor */
 unsigned int defaultbg = 0;
 unsigned int defaultfg = 257;
 unsigned int defaultcs = 258;
 unsigned int defaultrcs= 258;
