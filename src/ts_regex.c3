<*
 Module ts_regex:

 A small regular expression engine. A pattern is parsed into a tree of
 nodes and is then compiled into a list of instructions, a backtracking
 virtual machine runs those instructions over the text.

 The engine works on bytes and not on characters. A text is a utf8 byte
 string, a pattern that holds a character outside of ascii does not match
 the way a reader of utf8 expects. The shorthand classes and the case
 folding of (?i) only know about ascii.

 The engine gives up when a search has used REGEX_MAX_STEPS steps, a
 pattern that walks back and forth over the same text, like (a*)*b, can
 use a lot of them. A search that gives up reports that there is no
 match.

 The engine does not know the groups that look ahead or behind, the
 groups that do not capture, the references to a group that was captured
 before and the flags that change the meaning of the text. The text is
 one long line, the anchors ^ and $ hold the whole text and not a line.
*>
module ts_regex;
import std::collections::list;
import std::core::mem;
import std::core::string;

<*
 The number of steps that one search may take. When the engine has used
 them all it gives up and the search reports that there is no match.
*>
const usz REGEX_MAX_STEPS = 1000000;

<*
 The number of alternatives that one search may keep. When the engine
 has used them all it gives up as well.
*>
const usz REGEX_MAX_STACK = 65536;

<*
 The largest number of copies that a bounded repetition may ask for.
*>
const usz REGEX_MAX_REPEAT = 1000;

<*
 The kind of an instruction of the program that a pattern is compiled
 into.
*>
enum InstrKind
{
	INSTR_CHAR,
	INSTR_ANY,
	INSTR_CLASS,
	INSTR_SPLIT,
	INSTR_JUMP,
	INSTR_SAVE,
	INSTR_MATCH,
	INSTR_BOL,
	INSTR_EOL,
	INSTR_MARK,
	INSTR_TEST,
}

<*
 One step of the program that a pattern is compiled into. The meaning of
 the two numbers depends on the kind, a character uses the first one for
 its byte, a class uses it for the place of the class in the list of the
 classes and a split uses them for the two ways that it can go.
*>
struct Instr
{
	InstrKind kind;
	usz a;
	usz b;
	bool ignore_case;
}

<*
 A range of bytes that a class accepts, the range includes both ends.
*>
struct CharRange
{
	char low;
	char high;
}

<*
 A set of bytes that a class accepts. The ranges live in the list of the
 ranges of the pattern, a negated class holds the ranges that it does
 not accept.
*>
struct ClassInfo
{
	usz first;
	usz count;
	bool negated;
}

<*
 The compiled form of a pattern. The value owns its memory, the caller
 releases it when it is done with it.
*>
struct Regex
{
	List{Instr} instructions;
	List{CharRange} ranges;
	List{ClassInfo} classes;
	List{usz} slot_value;
	List{bool} slot_valid;
	List{usz} loop_slots;
	usz group_count;
	String text;
	bool matched;
}

<*
 The kind of a node of the tree that a pattern is parsed into.
*>
enum NodeKind
{
	NODE_EMPTY,
	NODE_CHAR,
	NODE_ANY,
	NODE_CLASS,
	NODE_CAT,
	NODE_ALT,
	NODE_REPEAT,
	NODE_GROUP,
	NODE_BOL,
	NODE_EOL,
}

<*
 One node of the tree that a pattern is parsed into. The children of a
 node are named by their place, the first child is the left one and the
 second child is the right one.
*>
struct Node
{
	NodeKind kind;
	char ch;
	usz class_index;
	usz group_index;
	sz left;
	sz right;
	sz child;
	usz min;
	usz max;
	bool unbounded;
	bool greedy;
	bool ignore_case;
}

<*
 The kind of a shorthand class.
*>
enum ShortKind
{
	SHORT_DIGIT,
	SHORT_WORD,
	SHORT_SPACE,
}

<*
 The state of the parser that reads a pattern. The ranges and the
 classes of the pattern are written into the lists of the pattern itself.
*>
struct Parser
{
	String pattern;
	usz pos;
	List{Node} nodes;
	List{CharRange}* ranges;
	List{ClassInfo}* classes;
	usz group_count;
	bool ignore_case;
	bool failed;
}

<*
 One alternative of the backtracking machine, it holds the place in the
 program and in the text where the machine continues.
*>
struct Alt
{
	usz pc;
	usz sp;
	usz undo_height;
}

<*
 One undo of a capture, it holds the value that the slot had before the
 machine wrote to it.
*>
struct Undo
{
	usz slot;
	usz value;
	bool valid;
}

fn bool is_digit(char c) => c >= '0' && c <= '9';

<*
 The other case of an ascii letter, every other byte keeps its place.
*>
fn char swap_case(char c)
{
	if (c >= 'a' && c <= 'z')
	{
		return (char)(c - 32);
	}
	if (c >= 'A' && c <= 'Z')
	{
		return (char)(c + 32);
	}
	return c;
}

<*
 The lower case of an ascii letter, every other byte keeps its place.
*>
fn char to_lower(char c)
{
	if (c >= 'A' && c <= 'Z')
	{
		return (char)(c + 32);
	}
	return c;
}

<*
 Sort the ranges of a list and join the ones that touch each other.
*>
fn void merge_ranges(List{CharRange}* ranges)
{
	sz len = ranges.len();
	for (sz i = 1; i < len; i++)
	{
		CharRange key = ranges.get_ref(i)[0];
		sz j = i - 1;
		while (j >= 0 && ranges.get_ref(j)[0].low > key.low)
		{
			ranges.get_ref(j + 1)[0] = ranges.get_ref(j)[0];
			j--;
		}
		ranges.get_ref(j + 1)[0] = key;
	}
	sz written = 0;
	for (sz i = 0; i < len; i++)
	{
		CharRange item = ranges.get_ref(i)[0];
		if (written > 0)
		{
			CharRange* last = ranges.get_ref(written - 1);
			if ((usz)item.low <= (usz)(last.high) + 1)
			{
				if (item.high > last.high)
				{
					last.high = item.high;
				}
				continue;
			}
		}
		ranges.get_ref(written)[0] = item;
		written++;
	}
	for (sz i = len - 1; i >= written; i--)
	{
		ranges.remove_at(i);
	}
}

<*
 The bytes that a shorthand class accepts.
*>
fn void add_short_ranges(List{CharRange}* out, ShortKind kind)
{
	if (kind == SHORT_DIGIT)
	{
		out.push((CharRange){ .low = '0', .high = '9' });
		return;
	}
	if (kind == SHORT_WORD)
	{
		out.push((CharRange){ .low = '0', .high = '9' });
		out.push((CharRange){ .low = 'A', .high = 'Z' });
		out.push((CharRange){ .low = '_', .high = '_' });
		out.push((CharRange){ .low = 'a', .high = 'z' });
		return;
	}
	out.push((CharRange){ .low = '\t', .high = '\r' });
	out.push((CharRange){ .low = ' ', .high = ' ' });
}

<*
 The bytes that a shorthand class does not accept.
*>
fn void append_complement(List{CharRange}* ranges, List{CharRange}* out)
{
	List{CharRange} sorted;
	sorted.init(mem, 8);
	defer sorted.free();
	foreach (CharRange entry : ranges.array_view())
	{
		sorted.push(entry);
	}
	merge_ranges(&sorted);
	usz next = 0;
	bool done = false;
	foreach (CharRange entry : sorted.array_view())
	{
		usz low = (usz)(entry.low);
		usz high = (usz)(entry.high);
		if (low > next)
		{
			out.push((CharRange){ .low = (char)next, .high = (char)(low - 1) });
		}
		if (high >= 255)
		{
			done = true;
			break;
		}
		next = high + 1;
	}
	if (!done && next <= 255)
	{
		out.push((CharRange){ .low = (char)next, .high = (char)255 });
	}
}

fn void Parser.init(&self, String pattern, List{CharRange}* ranges, List{ClassInfo}* classes)
{
	self.pattern = pattern;
	self.pos = 0;
	self.nodes.init(mem, 16);
	self.ranges = ranges;
	self.classes = classes;
	self.group_count = 1;
	self.ignore_case = false;
	self.failed = false;
	// the node with the number zero stands for nothing at all
	self.nodes.push((Node){ .kind = NODE_EMPTY, .greedy = true });
}

fn void Parser.release(&self)
{
	self.nodes.free();
}

fn bool Parser.at_end(&self) => self.pos >= self.pattern.len;

fn char Parser.peek(&self) => self.pattern[self.pos];

fn sz Parser.add(&self, Node node)
{
	self.nodes.push(node);
	return (sz)self.nodes.len() - 1;
}

fn sz Parser.add_char(&self, char ch)
{
	return self.add((Node){ .kind = NODE_CHAR, .ch = ch, .greedy = true, .ignore_case = self.ignore_case });
}

fn sz Parser.add_any(&self)
{
	return self.add((Node){ .kind = NODE_ANY, .greedy = true });
}

fn sz Parser.add_bol(&self)
{
	return self.add((Node){ .kind = NODE_BOL, .greedy = true });
}

fn sz Parser.add_eol(&self)
{
	return self.add((Node){ .kind = NODE_EOL, .greedy = true });
}

fn sz Parser.add_class(&self, usz class_index)
{
	return self.add((Node){ .kind = NODE_CLASS, .class_index = class_index, .greedy = true, .ignore_case = self.ignore_case });
}

fn sz Parser.add_cat(&self, sz left, sz right)
{
	if (left == 0)
	{
		return right;
	}
	if (right == 0)
	{
		return left;
	}
	return self.add((Node){ .kind = NODE_CAT, .left = left, .right = right, .greedy = true });
}

fn sz Parser.add_alt(&self, sz left, sz right)
{
	if (left == 0)
	{
		return right;
	}
	if (right == 0)
	{
		return left;
	}
	return self.add((Node){ .kind = NODE_ALT, .left = left, .right = right, .greedy = true });
}

fn sz Parser.add_group(&self, sz child, usz group_index)
{
	return self.add((Node){ .kind = NODE_GROUP, .child = child, .group_index = group_index, .greedy = true });
}

fn sz Parser.add_repeat(&self, sz child, usz min, usz max, bool unbounded, bool greedy)
{
	return self.add((Node){
		.kind = NODE_REPEAT,
		.child = child,
		.min = min,
		.max = max,
		.unbounded = unbounded,
		.greedy = greedy,
	});
}

<*
 Read the number that a bounded repetition asks for.
*>
fn usz Parser.read_number(&self)
{
	usz value = 0;
	while (!self.at_end() && is_digit(self.peek()))
	{
		value = value * 10 + (usz)(self.peek() - '0');
		self.pos++;
	}
	return value;
}

<*
 A pattern is a number of choices that are separated by a bar, every
 choice is a number of pieces that follow each other.
*>
fn sz Parser.parse_alt(&self)
{
	sz left = self.parse_concat();
	if (self.failed)
	{
		return 0;
	}
	while (!self.at_end() && self.peek() == '|')
	{
		self.pos++;
		sz right = self.parse_concat();
		if (self.failed)
		{
			return 0;
		}
		left = self.add_alt(left, right);
	}
	return left;
}

fn sz Parser.parse_concat(&self)
{
	sz left = 0;
	while (!self.at_end() && self.peek() != '|' && self.peek() != ')')
	{
		sz item = self.parse_repeat();
		if (self.failed)
		{
			return 0;
		}
		if (item == 0)
		{
			continue;
		}
		left = self.add_cat(left, item);
	}
	return left;
}

<*
 A piece of a pattern with the number of times that it may be there.
*>
fn sz Parser.parse_repeat(&self)
{
	sz atom = self.parse_atom();
	if (self.failed)
	{
		return 0;
	}
	if (atom == 0)
	{
		return 0;
	}
	if (self.at_end())
	{
		return atom;
	}
	char c = self.peek();
	if (c == '*' || c == '+' || c == '?')
	{
		self.pos++;
		bool greedy = true;
		if (!self.at_end() && self.peek() == '?')
		{
			self.pos++;
			greedy = false;
		}
		if (c == '?')
		{
			return self.add_repeat(atom, 0, 1, false, greedy);
		}
		if (c == '+')
		{
			return self.add_repeat(atom, 1, 0, true, greedy);
		}
		return self.add_repeat(atom, 0, 0, true, greedy);
	}
	if (c == '{')
	{
		self.pos++;
		if (self.at_end() || !is_digit(self.peek()))
		{
			// there is no number behind the brace
			self.failed = true;
			return 0;
		}
		usz min = self.read_number();
		usz max = min;
		bool unbounded = false;
		if (!self.at_end() && self.peek() == ',')
		{
			self.pos++;
			if (!self.at_end() && self.peek() == '}')
			{
				unbounded = true;
			}
			else
			{
				if (self.at_end() || !is_digit(self.peek()))
				{
					self.failed = true;
					return 0;
				}
				max = self.read_number();
				if (max < min)
				{
					self.failed = true;
					return 0;
				}
			}
		}
		if (self.at_end() || self.peek() != '}')
		{
			self.failed = true;
			return 0;
		}
		self.pos++;
		bool greedy = true;
		if (!self.at_end() && self.peek() == '?')
		{
			self.pos++;
			greedy = false;
		}
		if (!unbounded && max > REGEX_MAX_REPEAT)
		{
			// the repetition is too large to compile
			self.failed = true;
			return 0;
		}
		return self.add_repeat(atom, min, max, unbounded, greedy);
	}
	return atom;
}

<*
 One piece of a pattern.
*>
fn sz Parser.parse_atom(&self)
{
	if (self.at_end())
	{
		self.failed = true;
		return 0;
	}
	char c = self.peek();
	switch (c)
	{
		case '(':
			return self.parse_group();
		case '[':
			return self.parse_class();
		case '.':
			self.pos++;
			return self.add_any();
		case '^':
			self.pos++;
			return self.add_bol();
		case '$':
			self.pos++;
			return self.add_eol();
		case '\\':
			return self.parse_escape();
		case '*':
		case '+':
		case '?':
		case ')':
			// there is nothing to repeat or the group is closed too early
			self.failed = true;
			return 0;
		default:
			self.pos++;
			return self.add_char(c);
	}
}

<*
 A group of pieces, the number of the group is the place that its
 bracket has in the pattern.
*>
fn sz Parser.parse_group(&self)
{
	self.pos++;
	if (!self.at_end() && self.peek() == '?')
	{
		// the only group that starts with a question mark is (?i)
		if (self.pos + 2 < self.pattern.len && self.pattern[self.pos + 1] == 'i' && self.pattern[self.pos + 2] == ')')
		{
			self.pos += 3;
			self.ignore_case = true;
			return 0;
		}
		self.failed = true;
		return 0;
	}
	usz group_index = self.group_count;
	self.group_count++;
	sz inner = self.parse_alt();
	if (self.failed)
	{
		return 0;
	}
	if (self.at_end() || self.peek() != ')')
	{
		// the group is not closed
		self.failed = true;
		return 0;
	}
	self.pos++;
	return self.add_group(inner, group_index);
}

<*
 A character that is written down with a backslash in front of it.
*>
fn sz Parser.parse_escape(&self)
{
	self.pos++;
	if (self.at_end())
	{
		// the pattern ends with a backslash
		self.failed = true;
		return 0;
	}
	char c = self.peek();
	switch (c)
	{
		case 'd':
			self.pos++;
			return self.add_short_class(SHORT_DIGIT, false);
		case 'D':
			self.pos++;
			return self.add_short_class(SHORT_DIGIT, true);
		case 'w':
			self.pos++;
			return self.add_short_class(SHORT_WORD, false);
		case 'W':
			self.pos++;
			return self.add_short_class(SHORT_WORD, true);
		case 's':
			self.pos++;
			return self.add_short_class(SHORT_SPACE, false);
		case 'S':
			self.pos++;
			return self.add_short_class(SHORT_SPACE, true);
		case 'n':
			self.pos++;
			return self.add_char('\n');
		case 't':
			self.pos++;
			return self.add_char('\t');
		case 'r':
			self.pos++;
			return self.add_char('\r');
		case '\\':
		case '.':
		case '*':
		case '+':
		case '?':
		case '(':
		case ')':
		case '[':
		case ']':
		case '{':
		case '}':
		case '|':
		case '^':
		case '$':
		case '-':
			self.pos++;
			return self.add_char(c);
		default:
			// the backslash does not stand for a character that the engine knows
			self.failed = true;
			return 0;
	}
}

<*
 A class of characters, the class holds the bytes between two brackets.
*>
fn sz Parser.parse_class(&self)
{
	self.pos++;
	bool negated = false;
	if (!self.at_end() && self.peek() == '^')
	{
		negated = true;
		self.pos++;
	}
	usz first = (usz)self.ranges.len();
	bool has_item = false;
	while (!self.at_end() && self.peek() != ']')
	{
		if (!self.parse_class_item())
		{
			return 0;
		}
		has_item = true;
	}
	if (self.at_end())
	{
		// the class is not closed
		self.failed = true;
		return 0;
	}
	self.pos++;
	if (!has_item)
	{
		// the class is empty
		self.failed = true;
		return 0;
	}
	usz count = (usz)self.ranges.len() - first;
	List{CharRange} merged;
	merged.init(mem, 8);
	defer merged.free();
	for (usz i = 0; i < count; i++)
	{
		merged.push(self.ranges.get_ref((sz)(first + i))[0]);
	}
	merge_ranges(&merged);
	while ((usz)self.ranges.len() > first)
	{
		self.ranges.remove_at(self.ranges.len() - 1);
	}
	foreach (CharRange entry : merged.array_view())
	{
		self.ranges.push(entry);
	}
	self.classes.push((ClassInfo){ .first = first, .count = (usz)merged.len(), .negated = negated });
	return self.add_class((usz)self.classes.len() - 1);
}

<*
 One piece of a class, it may be a range of bytes.
*>
fn bool Parser.parse_class_item(&self)
{
	char c = self.peek();
	if (c == '\\')
	{
		self.pos++;
		if (self.at_end())
		{
			self.failed = true;
			return false;
		}
		char e = self.peek();
		self.pos++;
		switch (e)
		{
			case 'd':
				self.add_range('0', '9');
				return true;
			case 'D':
				self.add_shorthand_complement(SHORT_DIGIT);
				return true;
			case 'w':
				add_short_ranges(self.ranges, SHORT_WORD);
				return true;
			case 'W':
				self.add_shorthand_complement(SHORT_WORD);
				return true;
			case 's':
				add_short_ranges(self.ranges, SHORT_SPACE);
				return true;
			case 'S':
				self.add_shorthand_complement(SHORT_SPACE);
				return true;
			case 'n':
				self.add_range('\n', '\n');
				return true;
			case 't':
				self.add_range('\t', '\t');
				return true;
			case 'r':
				self.add_range('\r', '\r');
				return true;
			default:
				self.add_range(e, e);
				return true;
		}
	}
	self.pos++;
	if (!self.at_end() && self.peek() == '-' && self.pos + 1 < self.pattern.len && self.pattern[self.pos + 1] != ']')
	{
		self.pos++;
		char high;
		if (!self.at_end() && self.peek() == '\\')
		{
			self.pos++;
			if (self.at_end())
			{
				self.failed = true;
				return false;
			}
			char e = self.peek();
			self.pos++;
			if (e == 'n')
			{
				high = '\n';
			}
			else if (e == 't')
			{
				high = '\t';
			}
			else if (e == 'r')
			{
				high = '\r';
			}
			else
			{
				high = e;
			}
		}
		else
		{
			if (self.at_end())
			{
				self.failed = true;
				return false;
			}
			high = self.peek();
			self.pos++;
		}
		if (high < c)
		{
			// the range runs backwards
			self.failed = true;
			return false;
		}
		self.add_range(c, high);
		return true;
	}
	self.add_range(c, c);
	return true;
}

fn void Parser.add_range(&self, char low, char high)
{
	self.ranges.push((CharRange){ .low = low, .high = high });
}

<*
 The bytes that a shorthand class does not accept.
*>
fn void Parser.add_shorthand_complement(&self, ShortKind kind)
{
	List{CharRange} positive;
	positive.init(mem, 8);
	defer positive.free();
	add_short_ranges(&positive, kind);
	List{CharRange} complement;
	complement.init(mem, 8);
	defer complement.free();
	append_complement(&positive, &complement);
	foreach (CharRange entry : complement.array_view())
	{
		self.ranges.push(entry);
	}
}

<*
 A class that holds only a shorthand, like \d.
*>
fn sz Parser.add_short_class(&self, ShortKind kind, bool negated)
{
	usz first = (usz)self.ranges.len();
	if (negated)
	{
		self.add_shorthand_complement(kind);
	}
	else
	{
		add_short_ranges(self.ranges, kind);
	}
	self.classes.push((ClassInfo){ .first = first, .count = (usz)self.ranges.len() - first, .negated = false });
	return self.add_class((usz)self.classes.len() - 1);
}

<*
 The state of the compiler that writes the program of a pattern.
*>
struct Compiler
{
	List{Instr}* instructions;
	List{Node}* nodes;
	List{usz}* loop_slots;
}

<*
 Put one instruction at the end of the program and give back the place
 that it took.
*>
fn usz emit(List{Instr}* out, InstrKind kind, usz a, usz b, bool ignore_case)
{
	out.push((Instr){ .kind = kind, .a = a, .b = b, .ignore_case = ignore_case });
	return (usz)out.len() - 1;
}

<*
 Write the program of a node of the tree of the pattern.
*>
fn void Compiler.compile_node(&self, sz node)
{
	if (node == 0)
	{
		return;
	}
	Node* current = self.nodes.get_ref(node);
	switch (current.kind)
	{
		case NODE_EMPTY:
			return;
		case NODE_CHAR:
			emit(self.instructions, INSTR_CHAR, (usz)current.ch, 0, current.ignore_case);
			return;
		case NODE_ANY:
			emit(self.instructions, INSTR_ANY, 0, 0, false);
			return;
		case NODE_CLASS:
			emit(self.instructions, INSTR_CLASS, current.class_index, 0, current.ignore_case);
			return;
		case NODE_BOL:
			emit(self.instructions, INSTR_BOL, 0, 0, false);
			return;
		case NODE_EOL:
			emit(self.instructions, INSTR_EOL, 0, 0, false);
			return;
		case NODE_CAT:
			self.compile_node(current.left);
			self.compile_node(current.right);
			return;
		case NODE_ALT:
		{
			usz split = emit(self.instructions, INSTR_SPLIT, 0, 0, false);
			self.compile_node(current.left);
			usz jump = emit(self.instructions, INSTR_JUMP, 0, 0, false);
			self.instructions.get_ref((sz)split)[0].b = (usz)self.instructions.len();
			self.compile_node(current.right);
			self.instructions.get_ref((sz)split)[0].a = split + 1;
			self.instructions.get_ref((sz)jump)[0].a = (usz)self.instructions.len();
			return;
		}
		case NODE_GROUP:
			emit(self.instructions, INSTR_SAVE, current.group_index * 2, 0, false);
			self.compile_node(current.child);
			emit(self.instructions, INSTR_SAVE, current.group_index * 2 + 1, 0, false);
			return;
		case NODE_REPEAT:
			self.compile_repeat(current);
			return;
	}
}

<*
 Write the program of a repetition, the copies that may be there are
 written into each other so that the machine can walk back to them. A
 repetition without an end stops when its body takes nothing, the machine
 writes the place where the body started and compares it with the place
 where the body ended.
*>
fn void Compiler.compile_repeat(&self, Node* current)
{
	for (usz i = 0; i < current.min; i++)
	{
		self.compile_node(current.child);
	}
	if (current.unbounded)
	{
		usz loop = (usz)self.instructions.len();
		usz split = emit(self.instructions, INSTR_SPLIT, 0, 0, false);
		usz slot = (usz)self.loop_slots.len();
		self.loop_slots.push(0);
		emit(self.instructions, INSTR_MARK, slot, 0, false);
		self.compile_node(current.child);
		usz test = emit(self.instructions, INSTR_TEST, slot, 0, false);
		emit(self.instructions, INSTR_JUMP, loop, 0, false);
		usz end = (usz)self.instructions.len();
		self.instructions.get_ref((sz)test)[0].b = end;
		if (current.greedy)
		{
			self.instructions.get_ref((sz)split)[0].a = split + 1;
			self.instructions.get_ref((sz)split)[0].b = end;
		}
		else
		{
			self.instructions.get_ref((sz)split)[0].a = end;
			self.instructions.get_ref((sz)split)[0].b = split + 1;
		}
		return;
	}
	self.compile_optional(current.child, current.max - current.min, current.greedy);
}

<*
 Write the program of the copies of a repetition that may be there.
*>
fn void Compiler.compile_optional(&self, sz child, usz count, bool greedy)
{
	if (count == 0)
	{
		return;
	}
	usz split = emit(self.instructions, INSTR_SPLIT, 0, 0, false);
	self.compile_node(child);
	self.compile_optional(child, count - 1, greedy);
	usz end = (usz)self.instructions.len();
	if (greedy)
	{
		self.instructions.get_ref((sz)split)[0].a = split + 1;
		self.instructions.get_ref((sz)split)[0].b = end;
	}
	else
	{
		self.instructions.get_ref((sz)split)[0].a = end;
		self.instructions.get_ref((sz)split)[0].b = split + 1;
	}
}

<*
 Compile a pattern into a form that the engine can run. The pattern uses
 the usual syntax:

	.              any character but a newline
	* + ?          greedy repetition, a ? behind them makes it lazy
	{n} {n,} {n,m} a bounded repetition
	[...]          a set of characters, a-b is a range, a leading ^ negates it
	^ $            the start and the end of the text
	|              either side of it
	( )            a group
	\d \D \w \W \s \S   a shorthand for a set of characters
	\n \t \r \\ \. \* \+ \? \( \) \[ \] \{ \} \| \^ \$   the character itself
	(?i)           the rest of the pattern does not care about the case

 The function returns nothing when the pattern is broken.
*>
fn Regex? regex_compile(String pattern)
{
	Regex result;
	result.instructions.init(mem, 32);
	result.ranges.init(mem, 32);
	result.classes.init(mem, 8);
	result.slot_value.init(mem, 16);
	result.slot_valid.init(mem, 16);
	result.loop_slots.init(mem, 8);
	result.group_count = 0;
	result.text = "";
	result.matched = false;
	bool broken = false;
	{
		Parser parser;
		parser.init(pattern, &result.ranges, &result.classes);
		defer parser.release();
		sz root = parser.parse_alt();
		if (parser.failed || !parser.at_end())
		{
			broken = true;
		}
		else
		{
			result.group_count = parser.group_count;
			usz slots = parser.group_count * 2;
			for (usz i = 0; i < slots; i++)
			{
				result.slot_value.push(0);
				result.slot_valid.push(false);
			}
			Compiler compiler;
			compiler.instructions = &result.instructions;
			compiler.nodes = &parser.nodes;
			compiler.loop_slots = &result.loop_slots;
			emit(&result.instructions, INSTR_SAVE, 0, 0, false);
			compiler.compile_node(root);
			emit(&result.instructions, INSTR_SAVE, 1, 0, false);
			emit(&result.instructions, INSTR_MATCH, 0, 0, false);
		}
	}
	if (broken)
	{
		result.release();
		return NOT_FOUND~;
	}
	return result;
}

<*
 True when the pattern matches somewhere in the text. The match does not
 have to cover the whole text.

 The search gives up when it has used REGEX_MAX_STEPS steps, a pattern
 that walks back and forth over the text can use a lot of them. A search
 that gives up reports that there is no match.
*>
fn bool regex_search(Regex* regex, String text)
{
	regex.text = text;
	regex.matched = false;
	usz slots = (usz)regex.slot_value.len();
	for (usz i = 0; i < slots; i++)
	{
		regex.slot_value.get_ref((sz)i)[0] = 0;
		regex.slot_valid.get_ref((sz)i)[0] = false;
	}
	List{Alt} stack;
	stack.init(mem, 32);
	defer stack.free();
	List{Undo} undo;
	undo.init(mem, 32);
	defer undo.free();
	usz steps = 0;
	for (usz start = 0; start <= text.len; start++)
	{
		if (run_match(regex, text, start, &steps, &stack, &undo))
		{
			regex.matched = true;
			return true;
		}
		if (steps > REGEX_MAX_STEPS)
		{
			// the pattern has walked over the text too many times
			return false;
		}
	}
	return false;
}

<*
 The text that a group of the last match took. The number of the group is
 its place in the pattern, the group that wraps the whole pattern is
 number 0. The text is a view into the text that was searched, it stays
 valid as long as that text does. A group that did not take part in the
 match has no text.
*>
fn String? regex_capture(Regex* regex, usz group)
{
	if (!regex.matched)
	{
		return NOT_FOUND~;
	}
	if (group >= regex.group_count)
	{
		return NOT_FOUND~;
	}
	usz slot = group * 2;
	if (!regex.slot_valid.get_ref((sz)slot)[0])
	{
		return NOT_FOUND~;
	}
	usz start = regex.slot_value.get_ref((sz)slot)[0];
	usz end = regex.slot_value.get_ref((sz)(slot + 1))[0];
	if (end <= start)
	{
		return "";
	}
	usz length = end - start;
	return regex.text[start..start + length - 1];
}

<*
 Release the compiled pattern.
*>
fn void Regex.release(&self)
{
	self.instructions.free();
	self.ranges.free();
	self.classes.free();
	self.slot_value.free();
	self.slot_valid.free();
	self.loop_slots.free();
	self.group_count = 0;
	self.text = "";
	self.matched = false;
}

<*
 True when the byte is in the class that the instruction points at.
*>
fn bool class_matches(Regex* regex, usz class_index, char c, bool ignore_case)
{
	ClassInfo* info = regex.classes.get_ref((sz)class_index);
	bool inside = class_has_byte(regex, info, c);
	if (!inside && ignore_case)
	{
		char other = swap_case(c);
		if (other != c)
		{
			inside = class_has_byte(regex, info, other);
		}
	}
	if (info.negated)
	{
		return !inside;
	}
	return inside;
}

fn bool class_has_byte(Regex* regex, ClassInfo* info, char c)
{
	for (usz i = 0; i < info.count; i++)
	{
		CharRange* range = regex.ranges.get_ref((sz)(info.first + i));
		if (c >= range.low && c <= range.high)
		{
			return true;
		}
	}
	return false;
}

fn bool char_matches(char c, Instr* instr)
{
	if (!instr.ignore_case)
	{
		return c == (char)instr.a;
	}
	return to_lower(c) == to_lower((char)instr.a);
}

<*
 Put the values of the slots back the way they were before the machine
 wrote to them.
*>
fn void unwind_to(Regex* regex, List{Undo}* undo, usz height)
{
	while ((usz)undo.len() > height)
	{
		Undo entry = undo.get_ref(undo.len() - 1)[0];
		undo.remove_at(undo.len() - 1);
		regex.slot_value.get_ref((sz)entry.slot)[0] = entry.value;
		regex.slot_valid.get_ref((sz)entry.slot)[0] = entry.valid;
	}
}

<*
 Run the program of the pattern over the text, starting at the given
 place. The machine walks back through the alternatives that it kept when
 it cannot go on.
*>
fn bool run_match(Regex* regex, String text, usz start, usz* steps, List{Alt}* stack, List{Undo}* undo)
{
	stack.clear();
	undo.clear();
	usz pc = 0;
	usz sp = start;
	while (true)
	{
		*steps = *steps + 1;
		if (*steps > REGEX_MAX_STEPS)
		{
			unwind_to(regex, undo, 0);
			return false;
		}
		Instr* instr = regex.instructions.get_ref((sz)pc);
		bool failed = false;
		switch (instr.kind)
		{
			case INSTR_CHAR:
				if (sp < text.len && char_matches(text[sp], instr))
				{
					sp++;
					pc++;
				}
				else
				{
					failed = true;
				}
				break;
			case INSTR_ANY:
				if (sp < text.len && text[sp] != '\n')
				{
					sp++;
					pc++;
				}
				else
				{
					failed = true;
				}
				break;
			case INSTR_CLASS:
				if (sp < text.len && class_matches(regex, instr.a, text[sp], instr.ignore_case))
				{
					sp++;
					pc++;
				}
				else
				{
					failed = true;
				}
				break;
			case INSTR_SPLIT:
				if ((usz)stack.len() >= REGEX_MAX_STACK)
				{
					unwind_to(regex, undo, 0);
					return false;
				}
				stack.push((Alt){ .pc = instr.b, .sp = sp, .undo_height = (usz)undo.len() });
				pc = instr.a;
				break;
			case INSTR_JUMP:
				pc = instr.a;
				break;
			case INSTR_SAVE:
			{
				usz slot = instr.a;
				undo.push((Undo){
					.slot = slot,
					.value = regex.slot_value.get_ref((sz)slot)[0],
					.valid = regex.slot_valid.get_ref((sz)slot)[0],
				});
				regex.slot_value.get_ref((sz)slot)[0] = sp;
				regex.slot_valid.get_ref((sz)slot)[0] = true;
				pc++;
				break;
			}
			case INSTR_MARK:
				regex.loop_slots.get_ref((sz)instr.a)[0] = sp;
				pc++;
				break;
			case INSTR_TEST:
				if (sp == regex.loop_slots.get_ref((sz)instr.a)[0])
				{
					// the body of the repetition took nothing, the loop ends
					pc = instr.b;
				}
				else
				{
					pc++;
				}
				break;
			case INSTR_BOL:
				if (sp == 0)
				{
					pc++;
				}
				else
				{
					failed = true;
				}
				break;
			case INSTR_EOL:
				if (sp == text.len)
				{
					pc++;
				}
				else
				{
					failed = true;
				}
				break;
			case INSTR_MATCH:
				return true;
			default:
				failed = true;
				break;
		}
		if (failed)
		{
			if (!stack.len())
			{
				unwind_to(regex, undo, 0);
				return false;
			}
			Alt alt = stack.get_ref(stack.len() - 1)[0];
			stack.remove_at(stack.len() - 1);
			unwind_to(regex, undo, alt.undo_height);
			pc = alt.pc;
			sp = alt.sp;
		}
	}
}
