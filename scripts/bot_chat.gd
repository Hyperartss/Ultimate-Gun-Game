## Premade chat for bots, written the way people actually type in a lobby: lowercase, short,
## the odd typo. world.gd picks a line for an event (and the bot's quirk, if it has one) and
## rate-limits it so the chat reads like a few people talking, not a script.
## A bot that says it's stepping away ("brb", "afk"...) really goes AFK for a while (AWAY_WORDS).
class_name BotChat
extends RefCounted

const LINES := {
	"start": ["glhf", "gl hf", "hi", "yo", "lets go", "o7", "gl", "hey guys", "first to the bfg wins", "this map again lol",
		"hello", "sup", "ready", "lets gooo", "gl all", "hf", "who's ready to lose", "warming up", "whats up gamers",
		"ok lets do this", "be nice to me pls", "i havent played in like a year"],
	# killing someone. normal players: friendly or neutral; ragers (kill_toxic): trash talk
	"kill": ["nice", "got em", "lol", "rip", "boom", "nt", "clean", "gotcha", "ha", "close one", "phew",
		"that was close", "finally got one", "sorry lol", "oops", "nice try", "gg", "yes", "ok that worked",
		"lucky shot", "got lucky there", "whew", "1", "bonk"],
	# most players: flat, short, no fuss either way
	"kill_neutral": ["got him", "lol", "ok", "there we go", "finally", "got one", "1", "k", "yep", "next", "rip",
		"took long enough", "about time", "lol ok", "that works", "gotcha", "boom", "ha"],
	"kill_toxic": ["ez", "sit", "gg go next", "too easy", "get rekt", "sorry not sorry", "u good?", "bye", "sleep",
		"ggez", "and stay down", "thats what i thought", "free", "cya", "calculated", "light work", "who's next",
		"outplayed", "where u going", "next", "lmao"],
	"headshot": ["HEADSHOT", "tap", "clean", "domed", "one tap", "boom headshot", "click", "right in the head",
		"deleted", "head", "hs", "pop"],
	# dying. normal players: good sports; ragers (death_salty): excuses and complaints
	"death": ["nice shot", "ns", "ok", "my bad", "rip", "ugh", "lol ok", "fair", "whatever", "unlucky",
		"ok that was good", "gg", "ok i deserved that", "oof", "lol", "dang", "wp", "nice one", "didnt see u",
		"ok fair", "almost had u", "so close", "good shot", "f", "ouch", "touche", "next time", "haha nice"],
	"death_neutral": ["ugh", "rip", "bruh", "ok", "lol", "damn", "welp", "really", "cmon", "oof", "bro", "of course",
		"great", "sure", "classic", "k", "ok then", "why", "every time", "here we go again", "i was right there",
		"one hp", "wow", "fine", "lmao"],
	"death_salty": ["bruh", "lag", "what", "how", "wtf was that", "i was reloading", "lucky", "bro", "????",
		"that didnt even hit me", "how did that hit", "my mouse slipped", "nooo", "i was afk", "the hitboxes in this game man",
		"i hate this map", "he was behind me", "this gun sucks", "teammate?? oh wait", "cmon", "seriously"],
	"losing": ["rough game lol", "im getting destroyed", "ok im bad today", "cant buy a kill", "this is not my round",
		"well this is going great", "i need a break lol", "warming up still", "yall are good", "lol im last",
		"at least im having fun", "one of those games"],
	"streak_chill": ["%s is on fire", "ok %s stop lol", "how are you so good %s", "%s again lol", "%s chill",
		"%s has my number today", "gg %s", "%s ur cracked", "ok %s i see you"],
	"humiliated_chill": ["noooo my level", "not the knife lol", "ok that was rude", "demoted lol", "aw man",
		"i was so close", "pain", "lmao fair", "back to the start i guess", "ouch my level"],
	"humiliated": ["NOOOO", "my level :(", "are u serious", "not the knife", "humiliated lmao", "bro demoted me",
		"why would u do that", "that is so rude", "NOT THE BAT", "i was so close", "pain", "ok who did that",
		"thats it im mad", "i will remember this", "you're evil", "demoted by a knife. great"],
	"rage": ["THIS GAME IS RIGGED", "how am i dying so much", "ok im actually mad now", "uninstalling",
		"this is so unfair", "WHAT IS THIS GAME", "i cant hit anything", "my aim is trash today", "WHY",
		"bro i hate this", "every single time", "im done", "this is literally impossible", "AAAAAA",
		"ok who keeps spawning behind me", "lag lag lag lag", "worst game ever", "i swear my mouse is broken",
		"stop", "this is not fun anymore", "fine. FINE.", "how is this fair"],
	"rage_at": ["%s stop", "%s leave me alone", "why is %s always behind me", "%s is so annoying",
		"%s whats ur problem", "ok %s you're dead next time", "%s get a life", "%s is tryharding",
		"can someone kill %s pls", "%s AGAIN??", "%s i swear", "%s ur not even good", "%s is smurfing"],
	"cheater_killed": ["%s is hacking", "report %s", "%s aimbot??", "how is %s doing that", "kick %s pls", "%s walls",
		"%s is cheating 100%", "nobody snaps like that %s", "%s turn it off", "reported %s", "%s spinbot?",
		"%s is literally hacking guys", "vote kick %s"],
	"cheater": ["skill issue", "ez", "get good", "im just good", "not hacking i swear", "gaming chair",
		"its called skill", "cry more", "cope", "i just have good crosshair placement", "200 ping btw",
		"ur all bad", "who's next"],
	"last_gun": ["last gun", "one more", "almost there", "knife time", "one kill left", "dont let me win", "final level",
		"someone stop me"],
	"overkill_chill": ["ok %s round 2", "im coming for you %s lol", "%s i want a rematch", "%s ok its personal now lol",
		"revenge time %s", "%s watch out im coming"],
	"overkill": ["ok you're dead", "im coming for you %s", "%s ur done", "stop killing me %s", "%s again??",
		"%s i'm hunting u now", "watch your back %s", "%s you made an enemy today"],
	"idle": ["anyone else lagging", "this map is so good", "lol", "who has the rocket launcher", "fps drop",
		"gg", "this game is fun", "how many guns left", "what level is everyone", "music slaps", "?",
		"the portal gun is so op", "who keeps camping", "anyone wanna 1v1", "my ping is crazy rn", "nice",
		"im so bad at this", "this lobby is sweaty", "what does the bfg do", "lightsaber is so fun",
		"is the bow even good", "who made this map", "i love the gravity gun", "lmao", "brb", "afk 1 sec"],
	"back": ["back", "im back", "back sorry", "ok back", "what did i miss", "b", "back, who killed me",
		"ok im here", "sorry had to do something"],
	"newbie": ["how do i reload", "what does G do", "which button is jump", "is this the tutorial", "sorry new",
		"how do i aim", "why am i so slow", "help", "how do u switch guns", "what are the controls",
		"why did my gun change", "is there a map", "how do i crouch", "i keep dying", "first time playing"],
	"friendly": ["friendly?", "dont shoot pls", "friends :)", "im friendly", "no shoot", "truce?", "peace",
		"we can be friends", "dont kill me pls", "hi friend", ":)", "be nice", "im not gonna shoot"],
	"friendly_angry": ["ok now ur dead", "i was being nice", "betrayed", "fine then", "wow", "rude",
		"thought we were friends", "i trusted u", "ok war it is"],
	"afk": ["brb", "afk", "1 sec", "dinner brb", "brb bathroom", "afk 2 min", "gotta go brb", "phone brb",
		"brb pizza", "door brb"],
	"bhop": ["bhop scripts ftw", "weeeee", "cant catch me", "speed", "zoom", "gotta go fast", "strafe jumping is an art",
		"bunny hop gang"],
	"camper": ["im not camping im defending", "corner is mine", "nobody comes here", "holding this angle",
		"its called strategy", "this spot is so good", "come get me", "camping is a valid tactic"],
	"spawncamp": ["get out of spawn lol", "spawn is mine", "welcome back", "again?", "cya at spawn", "free kills",
		"spawn trap time", "u should spawn somewhere else"],
	"demote": ["knife only", "demoting the leader", "coming for ur level", "bring the leader to me", "humble pie",
		"leader is mine", "nobody wins today", "back to pistol for u"],
}

## Saying one of these means stepping away: the bot really goes AFK for a bit.
const AWAY_WORDS := ["brb", "afk", "1 sec", "dinner", "phone", "door", "gotta go"]

## A line for `event`, with %s filled by `who` where the line has one.
static func line(event: String, who: String = "") -> String:
	var pool: Array = LINES.get(event, [])
	if pool.is_empty():
		return ""
	var s: String = pool[randi() % pool.size()]
	if s.contains("%s"):
		s = s.replace("%s", who.to_lower() if randf() < 0.6 else who)
	# people rarely bother with capitals or punctuation; the odd swapped letter
	if randf() < 0.08 and s.length() > 3:
		var i := randi_range(1, s.length() - 2)
		s = s.substr(0, i) + s[i + 1] + s[i] + s.substr(i + 2)
	return s

## Is this line someone saying they're stepping away?
static func is_away(text: String) -> bool:
	var t := text.to_lower()
	for w in AWAY_WORDS:
		if t.contains(w) and not t.contains("i was afk"):
			return true
	return false
