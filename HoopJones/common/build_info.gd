class_name BuildInfo
## Which build this is, for the log: the game writes a line such as
## "v1.0.0 · build 42 · Oct 18, 2026 5:39 PM · a1b2c3d" to it at start. Nothing is shown on screen.
##
## The version is Project Settings > Application > Config > Version, and it stays 1.0.0. The build
## number, commit and time come from build_stamp.gd, which the CI workflow writes. The time shows
## in the device's own time zone.

const Stamp := preload("res://common/build_stamp.gd")
const MONTHS := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]


## The full line, with the build stamp, for the log.
static func details() -> String:
	return format(
			str(ProjectSettings.get_setting("application/config/version", "")),
			Stamp.NUMBER,
			Stamp.COMMIT,
			Stamp.UNIX_TIME,
			int(Time.get_time_zone_from_system().get("bias", 0)))


## The line from its parts. `bias_minutes` is the time zone's
## offset from UTC (-420 for Pacific daylight time).
static func format(
		version: String, number: int, commit: String, unix_time: int, bias_minutes: int
) -> String:
	var parts := PackedStringArray()
	if not version.is_empty():
		parts.append("v" + version)
	if number <= 0:
		parts.append("dev build")
		return " · ".join(parts)
	parts.append("build %d" % number)
	var t := Time.get_datetime_dict_from_unix_time(unix_time + bias_minutes * 60)
	var hour12: int = (t.hour + 11) % 12 + 1
	var am_pm := "AM" if t.hour < 12 else "PM"
	var month: String = MONTHS[t.month - 1]
	parts.append("%s %d, %d %d:%02d %s" % [month, t.day, t.year, hour12, t.minute, am_pm])
	if not commit.is_empty():
		parts.append(commit)
	return " · ".join(parts)
