OpenSSH portable 10.6p2 is released; the nixpkgs pin has 10.6p1.

- Release notes: https://www.openssh.com/releasenotes.html
- Listing: https://cdn.openbsd.org/pub/OpenBSD/OpenSSH/portable/

Nothing is applied automatically. The fix arrives with a nixpkgs bump (vbump); a security release that cannot wait is an override in `features/network/ssh`.

<!-- vwatch:openssh:10.6p2 -->
