/*
 * Harbor plays no discs, but mpv will not load without the DVD libraries it was built with.
 * fetch-libmpv.mjs builds this once under the name of each, with every function mpv asks for
 * leading here. Zero is how all of them that open something say that they could not.
 */
long long no_dvd(void) {
    return 0;
}
