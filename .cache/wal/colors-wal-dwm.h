static const char norm_fg[] = "#e4aa9f";
static const char norm_bg[] = "#0c0e0a";
static const char norm_border[] = "#9f766f";

static const char sel_fg[] = "#e4aa9f";
static const char sel_bg[] = "#DD1920";
static const char sel_border[] = "#e4aa9f";

static const char urg_fg[] = "#e4aa9f";
static const char urg_bg[] = "#E2181C";
static const char urg_border[] = "#E2181C";

static const char *colors[][3]      = {
    /*               fg           bg         border                         */
    [SchemeNorm] = { norm_fg,     norm_bg,   norm_border }, // unfocused wins
    [SchemeSel]  = { sel_fg,      sel_bg,    sel_border },  // the focused win
    [SchemeUrg] =  { urg_fg,      urg_bg,    urg_border },
};
