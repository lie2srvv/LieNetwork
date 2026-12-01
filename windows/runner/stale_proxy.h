#ifndef RUNNER_STALE_PROXY_H_
#define RUNNER_STALE_PROXY_H_

// Clears a WinINet proxy left behind by this app after its Core was killed.
// Only a proxy pointing at 127.0.0.1 with a port nothing listens on is cleared,
// so a proxy someone else set is left alone.
bool ClearStaleProxy();

#endif  // RUNNER_STALE_PROXY_H_
