// What the shipped build carries. The Mac edition is the only desktop build, so these are
// fixed values. They stay plain constants on purpose: the bundler folds a condition on one
// of them, so a section that is off takes its code and its artwork out of the build, where
// a setting read at run time would only hide it.

/** CloudStream and Aniyomi extensions, and the Java runtime they need. */
export const HAS_ANDROID_EXTENSIONS = false;
/** The seasonal pages, with their artwork. */
export const HAS_SEASONAL = false;
/** The download made by scripts/mac-build.sh, which carries GPL software. */
export const IS_MAC_EDITION = true;
