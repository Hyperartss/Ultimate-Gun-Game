## Premade chat for bots, written the way people actually type in a lobby: lowercase, short,
## the odd typo. world.gd picks a line for an event (and the bot's quirk, if it has one) and
## rate-limits it so the chat reads like a few people talking, not a script.
class_name BotChat
extends RefCounted

const LINES := {
	"start": ["glhf", "gl hf", "hi", "yo", "lets go", "o7", "gl", "hey guys", "first to the bfg wins", "this map again lol"],
	"kill": ["ez", "nice", "got em", "lol", "sit", "gg go next", "too easy", "rip", "outplayed", "boom", "1", "where u going"],
	"headshot": ["HEADSHOT", "tap", "clean", "domed", "one tap", "boom headshot"],
	"death": ["bruh", "lag", "what", "how", "ok", "nice shot", "ns", "wtf was that", "i was reloading", "lucky", "my bad",
		"bro", "rip", "ugh", "that didnt even hit me"],
	"humiliated": ["NOOOO", "my level :(", "are u serious", "not the knife", "humiliated lmao", "bro demoted me",
		"why would u do that", "that is so rude"],
	"cheater_killed": ["%s is hacking", "report %s", "%s aimbot??", "how is %s doing that", "kick %s pls", "%s walls"],
	"cheater": ["skill issue", "ez", "get good", "im just good", "not hacking i swear", "gaming chair"],
	"last_gun": ["last gun", "one more", "almost there", "knife time"],
	"overkill": ["ok you're dead", "im coming for you %s", "%s ur done", "stop killing me %s", "%s again??"],
	"idle": ["anyone else lagging", "this map is so good", "brb", "lol", "who has the rocket launcher", "fps drop",
		"gg", "this game is fun", "how many guns left", "what level is everyone", "music slaps", "?"],
	"newbie": ["how do i reload", "what does G do", "which button is jump", "is this the tutorial", "sorry new",
		"how do i aim", "why am i so slow", "help"],
	"friendly": ["friendly?", "dont shoot pls", "friends :)", "im friendly", "no shoot", "truce?", "peace"],
	"friendly_angry": ["ok now ur dead", "i was being nice", "betrayed", "fine then", "wow"],
	"afk": ["brb", "afk", "1 sec", "dinner brb"],
	"bhop": ["bhop scripts ftw", "weeeee", "cant catch me", "speed", "zoom"],
	"camper": ["im not camping im defending", "corner is mine", "nobody comes here", "holding this angle"],
	"spawncamp": ["get out of spawn lol", "spawn is mine", "welcome back", "again?", "cya at spawn"],
	"demote": ["knife only", "demoting the leader", "coming for ur level", "bring the leader to me", "humble pie"],
}

## A line for `event`, with %s filled by `who` where the line has one.
static func line(event: String, who: String = "") -> String:
	var pool: Array = LINES.get(event, [])
	if pool.is_empty():
		return ""
	var s: String = pool[randi() % pool.size()]
	if s.contains("%s"):
		s = s % (who.to_lower() if randf() < 0.6 else who)
	# people rarely bother with capitals or punctuation
	if randf() < 0.08 and s.length() > 3:
		var i := randi_range(1, s.length() - 2)
		s = s.substr(0, i) + s[i + 1] + s[i] + s.substr(i + 2)
	return s
