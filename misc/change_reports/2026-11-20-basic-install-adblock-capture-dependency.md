# Basic Install AdBlock Capture Dependency

## Cause

Basic Install selects the standard-packages component, not the dedicated AdBlock
installer. The tcpdump dependency previously existed only in the latter, so an
already-installed AdBlock could retain enabled reporting without a capture binary.

## Fix

- Share the capture package check in openwalla-standalone-common.sh.
- Call it from the dedicated AdBlock installer.
- Basic/standard installation also calls it when adblock.sh or AdBlock's init
  script is present. It does not install AdBlock when absent.
- Install tcpdump-mini if no tcpdump executable exists. Preserve an existing
  executable. For native interface `any`, request full tcpdump instead.
- Propagate package installation failure rather than silently skipping it.
- Leave AdBlock/reporting settings and service enabled/running state unchanged.
  Log that AdBlock needs restarting if capture was previously missing.
- This dependency repair does not redeploy the Openwalla collector during Basic;
  use the AdBlock installer to deploy/update that component.

## Verification

- 18 dependency and real-PCAP collector tests passed.
- Tests cover both entry points, AdBlock absent/present, existing tcpdump, the any
  interface requirement, and installation failures.
- Shell syntax, targeted Dart analysis, and whitespace checks passed.
- No router packages installed, APK built, or GitHub push performed.

## Deployment

Publish the scripts to GitHub main before rerunning Basic Install, because Router
Setup downloads them from there. Restart AdBlock after adding a missing capture
package. A dedicated AdBlock reinstall is still needed for collector updates.
