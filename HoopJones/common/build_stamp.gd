## Which build this is.
##
## The build workflow's "Stamp the build" step overwrites this file in its own checkout just
## before exporting. The committed values mean "not a CI build": running from the editor, or a
## local export. build_info.gd shows them.

## The CI run's number; 0 when not built by CI.
const NUMBER := 0
## First 7 characters of the commit.
const COMMIT := ""
## Seconds since 1970-01-01 UTC.
const UNIX_TIME := 0
