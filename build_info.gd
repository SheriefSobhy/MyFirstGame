extends RefCounted
## The build label on the main menu (date + short commit). The build scripts
## (build_all.bat, publish.bat via tools/stamp_build.bat) rewrite LABEL just
## before exporting; "dev" = run from the editor / a test.

const LABEL := "dev"
