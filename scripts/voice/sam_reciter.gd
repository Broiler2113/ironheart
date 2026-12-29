class_name SamReciter
extends RefCounted
## Text -> SamSynth's sounds, as SAM's "Reciter" did it: known words from
## `data/voice/lexicon.txt` (the game's own words out of the CMU Pronouncing
## Dictionary, written by tools/sam_render.gd, and ours in VoiceConfig.words),
## numbers spelled out, and letter rules for whatever is left, such as a
## kaiju's name.

const LEXICON: String = "res://data/voice/lexicon.txt"
const ONES: Array[String] = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve",
	"thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
const TENS: Array[String] = ["", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]
## Small words nobody leans on.
const LIGHT: Array[String] = ["a", "an", "the", "to", "of", "in", "on", "at", "is", "are", "was", "it", "you", "your", "and", "or", "for", "be",
	"with", "that", "this", "will", "can", "i", "we", "us", "its", "it's", "has", "have", "from", "as", "but", "our", "my", "he", "if", "by"]
## Letters (a pattern from where the reader stands) -> sounds, the first that fits.
const RULES: Array[Array] = [
	["tion\\b", "SH AH0 N"], ["ough", "AO"], ["augh", "AO"], ["eigh", "EY"], ["igh", "AY"], ["tch", "CH"], ["sch", "SH"], ["ch", "CH"],
	["sh", "SH"], ["th", "TH"], ["ph", "F"], ["gh", "G"], ["ck", "K"], ["qu", "K W"], ["ng\\b", "NG"], ["nk", "NG K"], ["wh", "W"],
	["(?<=\\b)kn", "N"], ["(?<=\\b)wr", "R"], ["(?<=\\b)y", "Y"], ["x", "K S"], ["c(?=[eiy])", "S"], ["[ckq]", "K"], ["j", "JH"], ["b", "B"], ["d", "D"], ["f", "F"],
	["g", "G"], ["h", "HH"], ["l", "L"], ["m", "M"], ["n", "N"], ["p", "P"], ["r", "R"], ["s", "S"], ["t", "T"], ["v", "V"], ["w", "W"], ["z", "Z"],
	["ai\\b", "AY"], ["ee|ea|ie", "IY"], ["oo|ew|ue", "UW"], ["ou|ow", "AW"], ["oi|oy", "OY"], ["ai|ay|ei|ey", "EY"], ["au|aw", "AO"], ["oa", "OW"],
	["ar", "AA R"], ["er|ir|ur", "ER"], ["or", "AO R"], ["io", "IY OW"],
	["a(?=[^aeiouy]e\\b)", "EY"], ["i(?=[^aeiouy]e\\b)", "AY"], ["o(?=[^aeiouy]e\\b)", "OW"], ["u(?=[^aeiouy]e\\b)", "UW"],
	["(?<=[^aeiouy])e\\b", ""], ["a\\b", "AH"], ["[iy]\\b", "IY"], ["o\\b", "OW"], ["u", "UH"], ["a", "AE"], ["e", "EH"], ["[iy]", "IH"], ["o", "AO"],
]

static var _words: Dictionary[String, String] = {}
static var _rules: Array[RegEx] = []
static var _token: RegEx = null
static var _made := Mutex.new()


static func sounds(text: String) -> String:
	_load()
	var out := PackedStringArray()
	for m: RegExMatch in _token.search_all(text.to_lower()):
		var t: String = m.get_string()
		if t == "%":
			out.append(word("percent"))
		elif t.is_valid_int():
			out.append(" / ".join(Array(number(t)).map(word)))
		elif t[0] >= "a" and t[0] <= "z":
			out.append(word(t))
		else:
			out.append("," if t in [";", ":"] else t)
			continue
		out.append("/")
	return " ".join(out)


static func word(w: String) -> String:
	_load()
	var s: String = VoiceConfig.get_config().words.get(w, _words.get(w, ""))
	if s == "":
		return spell(w)
	return s.replace("1", "0") if w in LIGHT else s


static func knows(w: String) -> bool:
	_load()
	return VoiceConfig.get_config().words.has(w) or _words.has(w)


## "409" -> four hundred nine; "09" -> zero nine.
static func number(digits: String) -> PackedStringArray:
	var out := PackedStringArray()
	if digits.length() > 1 and digits[0] == "0" or digits.length() > 6:
		for d: String in digits:
			out.append(ONES[d.to_int()])
		return out
	var n: int = digits.to_int()
	if n >= 1000:
		out.append_array(number(str(floori(n / 1000.0))))
		out.append("thousand")
		n %= 1000
		if n == 0:
			return out
	if n >= 100:
		out.append_array([ONES[floori(n / 100.0)], "hundred"])
		n %= 100
		if n == 0:
			return out
	if n < 20:
		out.append(ONES[n])
	else:
		out.append(TENS[floori(n / 10.0)])
		if n % 10 > 0:
			out.append(ONES[n % 10])
	return out


## A word nobody wrote down, letter by letter; the first vowel is leaned on.
static func spell(w: String) -> String:
	_load()
	var out := PackedStringArray()
	var at: int = 0
	var leaned: bool = false
	while at < w.length():
		var next: int = at + 1
		for i: int in RULES.size():
			var m: RegExMatch = _rules[i].search(w, at)
			if m == null:
				continue
			for s: String in str(RULES[i][1]).split(" ", false):
				if s[0] in ["A", "E", "I", "O", "U"] and s.length() == 2:
					s += "0" if leaned else "1"
					leaned = true
				if out.is_empty() or out[-1] != s:  # "rr" is one R
					out.append(s)
			next = m.get_end()
			break
		at = next
	return " ".join(out)


static func _load() -> void:
	_made.lock()
	if _token == null:
		if FileAccess.file_exists(LEXICON):
			for l: String in FileAccess.get_file_as_string(LEXICON).split("\n", false):
				var gap: int = l.find(" ")
				if not l.begins_with(";"):
					_words[l.left(gap)] = l.substr(gap + 1)
		for r: Array in RULES:
			_rules.append(RegEx.create_from_string("\\G(?:%s)" % r[0]))
		_token = RegEx.create_from_string("[a-z][a-z']*|\\d+|[%,.?!;:]")
	_made.unlock()
