<*
 Module ts_query:

 The query language of the runtime. A query is a piece of text that
 describes a shape of a syntax tree, it is parsed once into patterns
 and a cursor matches those patterns against a tree.

 The parser understands the following:

 - a node pattern       (pair key: (string) value: (number))
 - an anonymous token   "{"   ","
 - a wildcard           _      any node
 - a named wildcard     (_)    any node that has a name
 - a field constraint   field: (child)
 - a negated field      !field
 - an alternation       [ (a) (b) ]   and   [ "x" "y" ]
 - a quantifier         (a)?   (b)*   (c)+
 - an anchor            .
 - a capture            @name
 - a predicate          #eq? @a @b
 - a comment            ; up to the end of the line

 The limits of the implementation are:

 - a quantifier may follow a node or an alternation
 - the anchor "." marks the first child of a parent
 - the anchor "." marks the neighbour of the step before it
 - the anchor "." marks the last child with a name of a parent
 - "#match?" does not run a regular expression
 - "#match?" looks for the text of the pattern in the text of the node
 - a predicate that the cursor does not know never changes the matches
 - the name of a predicate keeps the mark that ends it
 - the name of the predicate "#eq?" is "eq?"
 - the text of a predicate argument stands in the field "literal"
 - the field "literal" is empty when the argument is a capture
 - a group of siblings holds the steps of the group as steps of the parent

 The module does not run the predicates itself, the cursor runs the
 predicates that it understands and the caller can ask for the
 predicates of a pattern and run the rest itself.

 The numbers of the captures and of the string values are stable, they
 follow the order in which the names and the texts show up in the
 source of the query. A capture that is used twice has one number.
*>
module ts_query;
import std::collections::list;
import std::core::mem;
import std::core::string;
import ts_language;
import ts_regex;

<*
 The kinds of step that a pattern is made of.
*>
const uint STEP_NAMED = 0;
const uint STEP_ANONYMOUS = 1;
const uint STEP_WILDCARD = 2;
const uint STEP_NAMED_WILDCARD = 3;
const uint STEP_ALTERNATION = 4;

<*
 The quantifiers that a step may carry.
*>
const uint QUANTIFIER_NONE = 0;
const uint QUANTIFIER_OPTIONAL = 1;
const uint QUANTIFIER_STAR = 2;
const uint QUANTIFIER_PLUS = 3;

<*
 The kinds of error that the parser reports.
*>
const uint QUERY_ERROR_NONE = 0;
const uint QUERY_ERROR_SYNTAX = 1;
const uint QUERY_ERROR_NODE_TYPE = 2;
const uint QUERY_ERROR_FIELD = 3;
const uint QUERY_ERROR_CAPTURE = 4;
const uint QUERY_ERROR_STRUCTURE = 5;
const uint QUERY_ERROR_LANGUAGE = 6;
const uint QUERY_ERROR_REGEX = 7;

<*
 The place of a predicate that has no regular expression.
*>
const uint NO_REGEX = 0xFFFFFFFF;

<*
 One step of a pattern. A step is one node of the query tree, it knows
 the symbol that it matches, the captures that it takes, the fields that
 it must not have and the steps that must match its children.

 The steps of a pattern live in one table, the links between them live
 in the tables of the query. A step refers to its children, to its
 captures, to its negated fields and to the branches of an alternation
 with a first index and a count.
*>
struct QueryStep
{
	uint kind;
	ushort symbol;
	bool is_supertype;
	uint quantifier;
	uint field_id;
	bool anchor_before;
	bool anchor_after;
	uint capture_first;
	uint capture_count;
	uint child_first;
	uint child_count;
	uint negated_first;
	uint negated_count;
	uint alternative_first;
	uint alternative_count;
}

<*
 The name of a capture and the state of the capture. A capture that is
 disabled never shows up in a match.
*>
struct QueryCaptureInfo
{
	String name;
	bool disabled;
}

<*
 One argument of a predicate, it is either a capture or a text.
*>
struct QueryPredicateArg
{
	bool is_capture;
	uint capture_id;
	String literal;
}

<*
 A predicate of a pattern. The arguments of the predicate point into
 the table that the query keeps, they stay valid as long as the query
 lives.
*>
struct QueryPredicate
{
	String name;
	QueryPredicateArg[] args;
	uint arg_first;
	uint arg_count;
	uint offset;
	uint regex_index;
}

<*
 One pattern of a query. The root steps of a pattern are the steps
 that must match a node and the siblings that come after it.
*>
struct QueryPattern
{
	uint root_first;
	uint root_count;
	uint predicate_first;
	uint predicate_count;
	bool disabled;
}

<*
 A parsed query. The query is a value, it holds the patterns, the
 tables of the names and the tables of the links between the steps.

 The query is released with release, the patterns and the tables are
 freed with it.
*>
struct Query
{
	ts_language::Language language;
	List{QueryStep} steps;
	List{uint} child_links;
	List{uint} capture_links;
	List{uint} negated_links;
	List{uint} root_links;
	List{uint} alternative_links;
	List{QueryPattern} patterns;
	List{QueryCaptureInfo} captures;
	List{String} string_values;
	List{QueryPredicate} predicates;
	List{QueryPredicateArg} predicate_args;
	List{ts_regex::Regex} regexes;
}

<*
 The state of the parser. The parser reads the source of the query and
 fills the tables of the query.
*>
struct QueryParser
{
	Query* query;
	ts_language::Language* language;
	String source;
	usz pos;
	uint error_offset;
	uint error_type;
	bool item_is_predicate;
	List{QueryPredicate} pending_predicates;
}

<*
 The name of a node, a field or a predicate may not start with these.
*>
fn bool is_ident_start(char c)
{
	return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c == '-';
}

<*
 The name of a node, a field or a predicate may hold these.
*>
fn bool is_ident_char(char c)
{
	return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c == '-';
}

<*
 A capture name may hold a dot as well, the dot may not be the last
 character of the name so that an anchor behind a capture stays an
 anchor.
*>
fn bool is_capture_char(char c, char next)
{
	if (is_ident_char(c)) return true;
	if (c == '.') return is_ident_char(next);
	return false;
}

<*
 True when the parser stands at the end of the source.
*>
fn bool QueryParser.at_end(&self) => self.pos >= self.source.len;

<*
 The character that the parser looks at, zero at the end of the source.
*>
fn char QueryParser.peek(&self) => self.pos < self.source.len ? self.source[self.pos] : '\0';

<*
 The character that comes after the one that the parser looks at.
*>
fn char QueryParser.peek_next(&self)
{
	return self.pos + 1 < self.source.len ? self.source[self.pos + 1] : '\0';
}

<*
 Move the parser one character forward.
*>
fn void QueryParser.advance(&self)
{
	if (self.pos < self.source.len) self.pos++;
}

<*
 Skip the white space and the comments.
*>
fn void QueryParser.skip_whitespace(&self)
{
	while (self.pos < self.source.len)
	{
		char c = self.source[self.pos];
		if (c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\f' || c == '\v')
		{
			self.pos++;
			continue;
		}
		if (c == ';')
		{
			while (self.pos < self.source.len && self.source[self.pos] != '\n') self.pos++;
			continue;
		}
		break;
	}
}

<*
 Remember the error and stop the parser. The first error wins.
*>
fn bool QueryParser.fail(&self, uint error_type)
{
	if (self.error_type == QUERY_ERROR_NONE)
	{
		self.error_type = error_type;
		self.error_offset = (uint)self.pos;
	}
	return false;
}

<*
 The name that stands at the parser, it points into the source.
*>
fn String QueryParser.parse_identifier(&self)
{
	usz start = self.pos;
	while (self.pos < self.source.len && is_ident_char(self.source[self.pos])) self.pos++;
	if (start == self.pos) return "";
	return self.source[start..self.pos - 1];
}

<*
 The name of a capture that stands at the parser, it points into the
 source.
*>
fn String QueryParser.parse_capture_name(&self)
{
	usz start = self.pos;
	while (self.pos < self.source.len)
	{
		char c = self.source[self.pos];
		char next = self.pos + 1 < self.source.len ? self.source[self.pos + 1] : '\0';
		if (!is_capture_char(c, next)) break;
		self.pos++;
	}
	if (start == self.pos) return "";
	return self.source[start..self.pos - 1];
}

<*
 The text of a string literal, the escapes of the query language are
 turned into the characters that they stand for. The caller owns the
 text.
*>
fn String QueryParser.parse_string_literal(&self)
{
	std::core::dstring::DString buffer;
	buffer.init(mem);
	defer buffer.free();
	while (true)
	{
		if (self.at_end()) break;
		char c = self.source[self.pos];
		self.advance();
		if (c == '"') break;
		if (c == '\\')
		{
			if (self.at_end()) break;
			char escaped = self.source[self.pos];
			self.advance();
			switch (escaped)
			{
				case 'n': buffer.append_char('\n'); break;
				case 't': buffer.append_char('\t'); break;
				case 'r': buffer.append_char('\r'); break;
				case 'b': buffer.append_char('\b'); break;
				case 'f': buffer.append_char('\f'); break;
				case '0': buffer.append_char('\0'); break;
				case '\\': buffer.append_char('\\'); break;
				case '"': buffer.append_char('"'); break;
				default: buffer.append_char(escaped); break;
			}
			continue;
		}
		buffer.append_char(c);
	}
	return buffer.copy_str(mem);
}

<*
 The number of the capture with the given name, a new name gets the
 next free number.
*>
fn uint QueryParser.capture_id_for(&self, String name)
{
	for (sz i = 0; i < self.query.captures.len(); i++)
	{
		if (self.query.captures.get_ref(i).name.compare_to(name) == 0) return (uint)i;
	}
	QueryCaptureInfo info;
	info.name = name.copy(mem);
	info.disabled = false;
	self.query.captures.push(info);
	return (uint)(self.query.captures.len() - 1);
}

<*
 The number of the string value with the given text, a text that shows
 up twice keeps its number.
*>
fn uint QueryParser.string_value_for(&self, String text)
{
	for (sz i = 0; i < self.query.string_values.len(); i++)
	{
		if (self.query.string_values.get_ref(i).compare_to(text) == 0) return (uint)i;
	}
	self.query.string_values.push(text.copy(mem));
	return (uint)(self.query.string_values.len() - 1);
}

<*
 The symbol that a node name stands for. A name that a grammar does
 not know is an error, a name of a supertype matches every node of one
 of its subtypes.
*>
fn bool QueryParser.resolve_node_name(&self, String name, ushort* symbol, bool* is_supertype)
{
	ushort[] type_names = self.language.supertypes();
	for (sz i = 0; i < type_names.len; i++)
	{
		if (try String type_name = self.language.symbol_name(type_names[i]))
		{
			if (type_name.compare_to(name) != 0) continue;
			*symbol = type_names[i];
			*is_supertype = true;
			return true;
		}
	}
	if (try ushort found = self.language.symbol_for_name(name, true))
	{
		*symbol = found;
		*is_supertype = false;
		return true;
	}
	return false;
}

<*
 Add a field that the node of a step must not have.
*>
fn void QueryParser.add_negated_field(&self, uint owner, uint field_id)
{
	ts_query::QueryStep* step = self.query.steps.get_ref((sz)owner);
	if (step.negated_count == 0) step.negated_first = (uint)self.query.negated_links.len();
	self.query.negated_links.push(field_id);
	step.negated_count++;
}

<*
 Add a capture to a step.
*>
fn void QueryParser.add_capture(&self, uint owner, uint capture_id)
{
	ts_query::QueryStep* step = self.query.steps.get_ref((sz)owner);
	if (step.capture_count == 0) step.capture_first = (uint)self.query.capture_links.len();
	self.query.capture_links.push(capture_id);
	step.capture_count++;
}

<*
 Parse the captures that stand behind a step.
*>
fn bool QueryParser.parse_captures(&self, uint owner)
{
	while (true)
	{
		self.skip_whitespace();
		if (self.peek() != '@') break;
		self.advance();
		String name = self.parse_capture_name();
		if (name.len == 0) return self.fail(QUERY_ERROR_CAPTURE);
		uint capture_id = self.capture_id_for(name);
		self.add_capture(owner, capture_id);
		// A quantifier behind a capture is parsed and ignored, the
		// capture takes the node of the step.
		char c = self.peek();
		if (c == '+' || c == '*') self.advance();
	}
	return true;
}

<*
 Parse a predicate, the name of the predicate holds the question mark
 or the exclamation mark that ends it.
*>
fn bool QueryParser.parse_predicate(&self)
{
	self.skip_whitespace();
	if (!is_ident_start(self.peek())) return self.fail(QUERY_ERROR_SYNTAX);
	usz name_start = self.pos;
	self.parse_identifier();
	char ending = self.peek();
	if (ending != '?' && ending != '!') return self.fail(QUERY_ERROR_SYNTAX);
	self.advance();

	QueryPredicate predicate;
	predicate.name = self.source[name_start..self.pos - 1].copy(mem);
	predicate.arg_first = 0;
	predicate.arg_count = 0;
	predicate.args = (QueryPredicateArg[]){};
	predicate.offset = (uint)name_start;
	predicate.regex_index = NO_REGEX;

	List{QueryPredicateArg} args;
	args.init(mem, 2);
	defer args.free();

	while (true)
	{
		self.skip_whitespace();
		char c = self.peek();
		if (c == ')' || c == '\0') break;
		if (c == '@')
		{
			self.advance();
			String capture_name = self.parse_capture_name();
			if (capture_name.len == 0) return self.fail(QUERY_ERROR_CAPTURE);
			QueryPredicateArg arg;
			arg.is_capture = true;
			arg.capture_id = self.capture_id_for(capture_name);
			arg.literal = "";
			args.push(arg);
			continue;
		}
		if (c == '"')
		{
			self.advance();
			String text = self.parse_string_literal();
			self.string_value_for(text);
			QueryPredicateArg arg;
			arg.is_capture = false;
			arg.capture_id = 0;
			arg.literal = text;
			args.push(arg);
			continue;
		}
		if (is_ident_start(c))
		{
			String text = self.parse_identifier();
			QueryPredicateArg arg;
			arg.is_capture = false;
			arg.capture_id = 0;
			arg.literal = text.copy(mem);
			args.push(arg);
			continue;
		}
		break;
	}

	predicate.arg_first = (uint)self.query.predicate_args.len();
	predicate.arg_count = (uint)args.len();
	for (sz i = 0; i < args.len(); i++) self.query.predicate_args.push(args.get_ref(i)[0]);
	self.pending_predicates.push(predicate);
	return true;
}

<*
 Parse the children of a node. The children are the steps that must
 match the children of the node, they are appended to the given list.
*>
fn bool QueryParser.parse_node_children(&self, uint owner, List{uint}* children)
{
	bool anchor_pending = false;
	while (true)
	{
		self.skip_whitespace();
		if (self.at_end()) return self.fail(QUERY_ERROR_SYNTAX);
		char c = self.source[self.pos];
		if (c == ')')
		{
			if (anchor_pending)
			{
				if (children.len() == 0) return self.fail(QUERY_ERROR_SYNTAX);
				uint last = children.get_ref(children.len() - 1)[0];
				self.query.steps.get_ref((sz)last).anchor_after = true;
			}
			self.advance();
			return true;
		}
		if (c == '!')
		{
			self.advance();
			self.skip_whitespace();
			if (!is_ident_start(self.peek())) return self.fail(QUERY_ERROR_SYNTAX);
			usz field_start = self.pos;
			String field_name = self.parse_identifier();
			ushort field_id = self.language.field_id_for_name(field_name) ?? 0;
			if (!field_id)
			{
				self.pos = field_start;
				return self.fail(QUERY_ERROR_FIELD);
			}
			self.add_negated_field(owner, (uint)field_id);
			continue;
		}
		if (c == '.')
		{
			self.advance();
			anchor_pending = true;
			continue;
		}
		if (c == '#')
		{
			self.advance();
			if (!self.parse_predicate()) return false;
			continue;
		}
		uint field_id = 0;
		if (is_ident_start(c) && c != '_')
		{
			usz save = self.pos;
			String field_name = self.parse_identifier();
			self.skip_whitespace();
			if (self.peek() != ':')
			{
				// The name does not stand for a field, the step that comes
				// after it may still be a wildcard.
				self.pos = save;
			}
			else
			{
				self.advance();
				ushort found = self.language.field_id_for_name(field_name) ?? 0;
				if (!found)
				{
					self.pos = save;
					return self.fail(QUERY_ERROR_FIELD);
				}
				field_id = (uint)found;
			}
		}
		if (!self.parse_item(children, field_id, anchor_pending)) return false;
		anchor_pending = false;
	}
}

<*
 Parse the body of a step, it is a node, a literal, a wildcard or an
 alternation.
*>
fn bool QueryParser.parse_item_body(&self, List{uint}* out, uint field_id, bool anchor_before)
{
	self.item_is_predicate = false;
	self.skip_whitespace();
	if (self.at_end()) return self.fail(QUERY_ERROR_SYNTAX);
	char c = self.source[self.pos];

	if (c == '(')
	{
		self.advance();
		return self.parse_parenthesized(out, field_id, anchor_before);
	}
	if (c == '"')
	{
		self.advance();
		return self.parse_literal(out, field_id, anchor_before);
	}
	if (c == '[')
	{
		self.advance();
		return self.parse_alternation(out, field_id, anchor_before);
	}
	if (c == '_' && !is_ident_char(self.peek_next()))
	{
		self.advance();
		ts_query::QueryStep step;
		step.kind = STEP_WILDCARD;
		step.symbol = 0;
		step.is_supertype = false;
		step.quantifier = QUANTIFIER_NONE;
		step.field_id = field_id;
		step.anchor_before = anchor_before;
		step.anchor_after = false;
		step.capture_first = 0;
		step.capture_count = 0;
		step.child_first = 0;
		step.child_count = 0;
		step.negated_first = 0;
		step.negated_count = 0;
		step.alternative_first = 0;
		step.alternative_count = 0;
		uint index = (uint)self.query.steps.len();
		self.query.steps.push(step);
		out.push(index);
		return true;
	}
	return self.fail(QUERY_ERROR_SYNTAX);
}

<*
 Parse a step that stands behind an open parenthesis. The parenthesis
 holds a node or a group of steps.
*>
fn bool QueryParser.parse_parenthesized(&self, List{uint}* out, uint field_id, bool anchor_before)
{
	self.skip_whitespace();
	char c = self.peek();

	// A parenthesis that holds a predicate holds no step at all.
	if (c == '#')
	{
		self.advance();
		if (!self.parse_predicate()) return false;
		self.skip_whitespace();
		if (self.peek() != ')') return self.fail(QUERY_ERROR_SYNTAX);
		self.advance();
		self.item_is_predicate = true;
		return true;
	}

	// A parenthesis that holds another parenthesis, a literal or an
	// alternation is a group of steps, the steps of the group are the
	// siblings of the steps around it.
	if (c == '(' || c == '"' || c == '[')
	{
		uint member_field = field_id;
		bool member_anchor = anchor_before;
		while (true)
		{
			if (!self.parse_item(out, member_field, member_anchor)) return false;
			member_field = 0;
			member_anchor = false;
			self.skip_whitespace();
			if (self.peek() == ')')
			{
				self.advance();
				return true;
			}
			if (self.at_end()) return self.fail(QUERY_ERROR_SYNTAX);
		}
	}

	if (!is_ident_start(c)) return self.fail(QUERY_ERROR_SYNTAX);
	usz name_start = self.pos;
	String name = self.parse_identifier();

	ts_query::QueryStep step;
	step.kind = STEP_NAMED;
	step.symbol = 0;
	step.is_supertype = false;
	step.quantifier = QUANTIFIER_NONE;
	step.field_id = field_id;
	step.anchor_before = anchor_before;
	step.anchor_after = false;
	step.capture_first = 0;
	step.capture_count = 0;
	step.child_first = 0;
	step.child_count = 0;
	step.negated_first = 0;
	step.negated_count = 0;
	step.alternative_first = 0;
	step.alternative_count = 0;

	if (name.len == 1 && name[0] == '_')
	{
		// (_) matches every node that has a name
		step.kind = STEP_NAMED_WILDCARD;
	}
	else if (!self.resolve_node_name(name, &step.symbol, &step.is_supertype))
	{
		self.pos = name_start;
		return self.fail(QUERY_ERROR_NODE_TYPE);
	}

	uint owner = (uint)self.query.steps.len();
	self.query.steps.push(step);

	List{uint} children;
	children.init(mem, 4);
	defer children.free();
	if (!self.parse_node_children(owner, &children)) return false;

	uint child_first = (uint)self.query.child_links.len();
	for (sz i = 0; i < children.len(); i++) self.query.child_links.push(children.get_ref(i)[0]);
	ts_query::QueryStep* stored = self.query.steps.get_ref((sz)owner);
	stored.child_first = child_first;
	stored.child_count = (uint)children.len();
	out.push(owner);
	return true;
}

<*
 Parse an anonymous token.
*>
fn bool QueryParser.parse_literal(&self, List{uint}* out, uint field_id, bool anchor_before)
{
	String text = self.parse_string_literal();
	ushort symbol = self.language.symbol_for_name(text, false) ?? 0;
	text.free(mem);
	if (!symbol) return self.fail(QUERY_ERROR_NODE_TYPE);

	ts_query::QueryStep step;
	step.kind = STEP_ANONYMOUS;
	step.symbol = symbol;
	step.is_supertype = false;
	step.quantifier = QUANTIFIER_NONE;
	step.field_id = field_id;
	step.anchor_before = anchor_before;
	step.anchor_after = false;
	step.capture_first = 0;
	step.capture_count = 0;
	step.child_first = 0;
	step.child_count = 0;
	step.negated_first = 0;
	step.negated_count = 0;
	step.alternative_first = 0;
	step.alternative_count = 0;
	uint index = (uint)self.query.steps.len();
	self.query.steps.push(step);
	out.push(index);
	return true;
}

<*
 Parse an alternation, the branches of the alternation are the steps
 that may match the node.
*>
fn bool QueryParser.parse_alternation(&self, List{uint}* out, uint field_id, bool anchor_before)
{
	List{uint} branches;
	branches.init(mem, 4);
	defer branches.free();

	while (true)
	{
		List{uint} branch;
		branch.init(mem, 2);
		if (!self.parse_item(&branch, 0, false))
		{
			branch.free();
			return false;
		}
		if (branch.len() != 1)
		{
			branch.free();
			return self.fail(QUERY_ERROR_STRUCTURE);
		}
		branches.push(branch.get_ref(0)[0]);
		branch.free();

		self.skip_whitespace();
		if (self.peek() == ']')
		{
			self.advance();
			break;
		}
		if (self.at_end()) return self.fail(QUERY_ERROR_SYNTAX);
	}

	ts_query::QueryStep step;
	step.kind = STEP_ALTERNATION;
	step.symbol = 0;
	step.is_supertype = false;
	step.quantifier = QUANTIFIER_NONE;
	step.field_id = field_id;
	step.anchor_before = anchor_before;
	step.anchor_after = false;
	step.capture_first = 0;
	step.capture_count = 0;
	step.child_first = 0;
	step.child_count = 0;
	step.negated_first = 0;
	step.negated_count = 0;
	step.alternative_first = (uint)self.query.alternative_links.len();
	step.alternative_count = (uint)branches.len();
	for (sz i = 0; i < branches.len(); i++) self.query.alternative_links.push(branches.get_ref(i)[0]);
	uint index = (uint)self.query.steps.len();
	self.query.steps.push(step);
	out.push(index);
	return true;
}

<*
 Parse one step of a pattern, a step may be a group of steps. The
 quantifier and the captures that stand behind the step belong to the
 first step of the group.
*>
fn bool QueryParser.parse_item(&self, List{uint}* out, uint field_id, bool anchor_before)
{
	sz mark = out.len();
	if (!self.parse_item_body(out, field_id, anchor_before)) return false;
	if (out.len() == mark)
	{
		// A group that holds a predicate holds no step at all.
		if (!self.item_is_predicate) return self.fail(QUERY_ERROR_SYNTAX);
		return true;
	}

	uint first = out.get_ref(mark)[0];
	uint quantifier = QUANTIFIER_NONE;
	char c = self.peek();
	if (c == '?')
	{
		quantifier = QUANTIFIER_OPTIONAL;
		self.advance();
	}
	else if (c == '*')
	{
		quantifier = QUANTIFIER_STAR;
		self.advance();
	}
	else if (c == '+')
	{
		quantifier = QUANTIFIER_PLUS;
		self.advance();
	}
	if (quantifier != QUANTIFIER_NONE)
	{
		// A quantifier behind a group of steps is not supported.
		if (out.len() - mark > 1) return self.fail(QUERY_ERROR_STRUCTURE);
		self.query.steps.get_ref((sz)first).quantifier = quantifier;
	}
	return self.parse_captures(first);
}

<*
 Parse one pattern of the query. The pattern ends where the next
 pattern begins.
*>
fn bool QueryParser.parse_pattern(&self)
{
	self.pending_predicates.clear();

	List{uint} roots;
	roots.init(mem, 2);
	defer roots.free();

	uint field_id = 0;
	bool anchor_before = false;
	self.skip_whitespace();
	if (is_ident_start(self.peek()) && self.peek() != '_')
	{
		usz save = self.pos;
		String field_name = self.parse_identifier();
		self.skip_whitespace();
		if (self.peek() != ':')
		{
			// The name does not stand for a field, the step that comes
			// after it may still be a wildcard.
			self.pos = save;
		}
		else
		{
			self.advance();
			ushort found = self.language.field_id_for_name(field_name) ?? 0;
			if (!found)
			{
				self.pos = save;
				return self.fail(QUERY_ERROR_FIELD);
			}
			field_id = (uint)found;
		}
	}
	else if (self.peek() == '.')
	{
		self.advance();
		anchor_before = true;
	}

	if (!self.parse_item(&roots, field_id, anchor_before)) return false;
	if (roots.len() == 0) return self.fail(QUERY_ERROR_SYNTAX);

	while (true)
	{
		self.skip_whitespace();
		if (self.peek() != '#') break;
		self.advance();
		if (!self.parse_predicate()) return false;
	}

	uint root_first = (uint)self.query.root_links.len();
	for (sz i = 0; i < roots.len(); i++) self.query.root_links.push(roots.get_ref(i)[0]);

	uint predicate_first = (uint)self.query.predicates.len();
	for (sz i = 0; i < self.pending_predicates.len(); i++)
	{
		self.query.predicates.push(self.pending_predicates.get_ref(i)[0]);
	}

	QueryPattern pattern;
	pattern.root_first = root_first;
	pattern.root_count = (uint)roots.len();
	pattern.predicate_first = predicate_first;
	pattern.predicate_count = (uint)self.pending_predicates.len();
	pattern.disabled = false;
	self.query.patterns.push(pattern);
	return true;
}

<*
 Parse every pattern of the source.
*>
fn bool QueryParser.parse_all(&self)
{
	while (true)
	{
		self.skip_whitespace();
		if (self.at_end()) break;
		if (!self.parse_pattern()) return false;
	}
	return true;
}

<*
 Parse a query. The query is empty when the source does not hold a
 valid query, the offset and the kind of the error are written to the
 pointers that the caller gives.

 @require error_offset != null : "The offset of the error must be given"
 @require error_type != null : "The kind of the error must be given"
*>
fn Query? query_new(ts_language::Language language, String source, uint* error_offset, uint* error_type)
{
	*error_offset = 0;
	*error_type = QUERY_ERROR_NONE;
	if (language.raw == null)
	{
		*error_type = QUERY_ERROR_LANGUAGE;
		return NOT_FOUND~;
	}

	Query query;
	query.language = language;
	query.steps.init(mem, 16);
	query.child_links.init(mem, 16);
	query.capture_links.init(mem, 16);
	query.negated_links.init(mem, 8);
	query.root_links.init(mem, 8);
	query.alternative_links.init(mem, 8);
	query.patterns.init(mem, 8);
	query.captures.init(mem, 8);
	query.string_values.init(mem, 8);
	query.predicates.init(mem, 8);
	query.predicate_args.init(mem, 8);
	query.regexes.init(mem, 4);

	QueryParser parser;
	parser.query = &query;
	parser.language = &language;
	parser.source = source;
	parser.pos = 0;
	parser.error_offset = 0;
	parser.error_type = QUERY_ERROR_NONE;
	parser.item_is_predicate = false;
	parser.pending_predicates.init(mem, 4);

	if (!parser.parse_all())
	{
		uint offset = parser.error_offset;
		uint kind = parser.error_type;
		parser.pending_predicates.free();
		query.release();
		*error_offset = offset;
		*error_type = kind;
		return NOT_FOUND~;
	}
	parser.pending_predicates.free();

	// The arguments of the predicates point into the table of the
	// arguments, the table does not grow any more.
	for (sz i = 0; i < query.predicates.len(); i++)
	{
		ts_query::QueryPredicate* predicate = query.predicates.get_ref(i);
		if (predicate.arg_count == 0)
		{
			predicate.args = (QueryPredicateArg[]){};
			continue;
		}
		QueryPredicateArg[] all = query.predicate_args.array_view();
		predicate.args = all[predicate.arg_first .. predicate.arg_first + predicate.arg_count - 1];
	}

	// The pattern of a match predicate is a regular expression, it is
	// compiled once here and run again and again by the cursor.
	for (sz i = 0; i < query.predicates.len(); i++)
	{
		ts_query::QueryPredicate* predicate = query.predicates.get_ref(i);
		predicate.regex_index = NO_REGEX;
		if (predicate.name.compare_to("match?") != 0) continue;
		if (predicate.args.len < 2) continue;
		if (predicate.args[1].is_capture) continue;
		if (try ts_regex::Regex regex = ts_regex::regex_compile(predicate.args[1].literal))
		{
			predicate.regex_index = (uint)query.regexes.len();
			query.regexes.push(regex);
			continue;
		}
		uint offset = predicate.offset;
		query.release();
		*error_offset = offset;
		*error_type = QUERY_ERROR_REGEX;
		return NOT_FOUND~;
	}

	return query;
}

<*
 Free the query and everything that it holds.
*>
fn void Query.release(&self)
{
	for (sz i = 0; i < self.captures.len(); i++)
	{
		self.captures.get_ref(i).name.free(mem);
	}
	self.captures.free();
	for (sz i = 0; i < self.string_values.len(); i++)
	{
		self.string_values.get_ref(i).free(mem);
	}
	self.string_values.free();
	for (sz i = 0; i < self.predicates.len(); i++)
	{
		self.predicates.get_ref(i).name.free(mem);
	}
	self.predicates.free();
	for (sz i = 0; i < self.regexes.len(); i++)
	{
		self.regexes.get_ref(i).release();
	}
	self.regexes.free();
	for (sz i = 0; i < self.predicate_args.len(); i++)
	{
		QueryPredicateArg* arg = self.predicate_args.get_ref(i);
		if (arg.is_capture) continue;
		String text = arg.literal;
		text.free(mem);
	}
	self.predicate_args.free();
	self.steps.free();
	self.child_links.free();
	self.capture_links.free();
	self.negated_links.free();
	self.root_links.free();
	self.alternative_links.free();
	self.patterns.free();
}

<*
 The number of patterns of the query.
*>
fn uint Query.pattern_count(&self) => (uint)self.patterns.len();

<*
 The number of captures of the query.
*>
fn uint Query.capture_count(&self) => (uint)self.captures.len();

<*
 The name of a capture, it is owned by the query and it must not be
 released by the caller.
*>
fn String? Query.capture_name_for_id(&self, uint index)
{
	if (index >= self.captures.len()) return NOT_FOUND~;
	return self.captures.get_ref((sz)index).name;
}

<*
 The text of a string value of the query, it is owned by the query and
 it must not be released by the caller.
*>
fn String? Query.string_value_for_id(&self, uint index)
{
	if (index >= self.string_values.len()) return NOT_FOUND~;
	return *self.string_values.get_ref((sz)index);
}

<*
 The predicates of a pattern. The slice is owned by the query, it stays
 valid as long as the query lives.
*>
fn QueryPredicate[] Query.predicates_for_pattern(&self, uint pattern_index)
{
	QueryPredicate[] empty;
	if (pattern_index >= self.patterns.len()) return empty;
	QueryPattern* pattern = self.patterns.get_ref((sz)pattern_index);
	if (pattern.predicate_count == 0) return empty;
	QueryPredicate[] all = self.predicates.array_view();
	return all[pattern.predicate_first .. pattern.predicate_first + pattern.predicate_count - 1];
}

<*
 True when the capture may show up in a match.
*>
fn bool Query.is_capture_enabled(&self, uint capture_id)
{
	if (capture_id >= self.captures.len()) return false;
	return !self.captures.get_ref((sz)capture_id).disabled;
}

<*
 Switch a pattern off, the pattern never matches again.
*>
fn void Query.disable_pattern(&self, uint pattern_index)
{
	if (pattern_index >= self.patterns.len()) return;
	self.patterns.get_ref((sz)pattern_index).disabled = true;
}

<*
 Switch a capture off, the captures with that name never show up in a
 match again.
*>
fn void Query.disable_capture(&self, String name)
{
	for (sz i = 0; i < self.captures.len(); i++)
	{
		if (self.captures.get_ref(i).name.compare_to(name) != 0) continue;
		self.captures.get_ref(i).disabled = true;
		return;
	}
}

<*
 Switch a capture on again.
*>
fn void Query.enable_capture(&self, String name)
{
	for (sz i = 0; i < self.captures.len(); i++)
	{
		if (self.captures.get_ref(i).name.compare_to(name) != 0) continue;
		self.captures.get_ref(i).disabled = false;
		return;
	}
}
