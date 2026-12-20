<*
 Module ts_query_cursor:

 The cursor of the runtime. A cursor runs a query against a tree and
 hands out the matches and the captures that it finds.

 The cursor walks the tree once when the query starts, it keeps the
 matches that it found and it hands them out one by one. The matches
 and the captures stay valid until the cursor runs another query.

 The cursor runs the predicates that it understands, a match that does
 not hold the predicates of its pattern is thrown away. The cursor runs
 "#eq?", "#not-eq?", "#any-of?", "#not-any-of?" and "#match?", the
 predicates that the cursor does not know never change the matches, the
 caller can ask the query for them and run them itself.

 The limits of the implementation are:

 - the matches come in the order of the nodes that they match
 - a pattern that matches the same node comes before another pattern
 - the limit of the matches counts the matches that the cursor keeps
 - the cursor stops when it holds that many matches
 - the cursor collects the matches when the query runs
 - the cursor does not walk the tree again for every match
*>
module ts_query_cursor;
import std::collections::list;
import std::core::mem;
import std::core::string;
import ts_lexer;
import ts_node;
import ts_query;
import ts_regex;

<*
 The number that stands for a limit that does not exist.
*>
const uint NO_LIMIT = 0xFFFFFFFF;

<*
 One capture of a match. The index is the number of the capture and
 the node is the node that the capture took.
*>
struct QueryCapture
{
	uint index;
	ts_node::Node node;
}

<*
 One match of a query. The captures of the match point into the table
 that the cursor keeps, they stay valid until the cursor hands out the
 next match or runs another query.
*>
struct QueryMatch
{
	uint pattern_index;
	uint capture_count;
	QueryCapture[] captures;
}

<*
 A match that the cursor keeps.
*>
struct StoredMatch
{
	uint pattern_index;
	uint capture_first;
	uint capture_count;
}

<*
 The captures that a match takes while it is matched. The state is
 used as a stack, a part of it can be thrown away when a part of a
 match does not hold.
*>
struct MatchState
{
	List{ts_node::Node} nodes;
	List{uint} ids;
}

<*
 Prepare the state of a match.
*>
fn void MatchState.init(&self)
{
	self.nodes.init(mem, 8);
	self.ids.init(mem, 8);
}

<*
 Throw the state away.
*>
fn void MatchState.free(&self)
{
	self.nodes.free();
	self.ids.free();
}

<*
 Throw the captures of the state away.
*>
fn void MatchState.clear(&self)
{
	self.nodes.clear();
	self.ids.clear();
}

<*
 The place in the state where the last capture stands.
*>
fn uint MatchState.mark(&self) => (uint)self.nodes.len();

<*
 Throw the captures that came after the mark away.
*>
fn void MatchState.rollback(&self, uint mark)
{
	while (self.nodes.len() > (sz)mark)
	{
		self.nodes.remove_at(self.nodes.len() - 1);
		self.ids.remove_at(self.ids.len() - 1);
	}
}

<*
 Take a node with a capture.
*>
fn void MatchState.push(&self, ts_node::Node node, uint capture_id)
{
	self.nodes.push(node);
	self.ids.push(capture_id);
}

<*
 The cursor of the runtime. The cursor holds the query that it runs,
 the node that it starts at and the matches that it found.
*>
struct QueryCursor
{
	ts_query::Query* query;
	ts_node::Node root;
	List{StoredMatch} matches;
	List{QueryCapture} captures;
	List{QueryCapture} visible;
	List{ts_node::ChildIterator} scratch;
	MatchState state;
	uint match_position;
	uint capture_match_position;
	uint capture_position;
	uint match_limit;
	bool exceeded_limit;
	bool stopped;
	uint start_byte;
	uint end_byte;
	ts_lexer::Point start_point;
	ts_lexer::Point end_point;
	bool has_byte_range;
	bool has_point_range;
}

<*
 The text that a node covers.
*>
fn String node_text(ts_node::Node node)
{
	if (!node.tree) return "";
	char[] source = node.tree.source;
	uint start = node.start_byte();
	uint end = node.end_byte();
	if (end <= start) return "";
	if (start >= (uint)source.len) return "";
	if (end > (uint)source.len) end = (uint)source.len;
	return (String)source[start..end - 1];
}

<*
 True when the first point stands after the second point.
*>
fn bool point_after(ts_lexer::Point first, ts_lexer::Point second)
{
	if (first.row != second.row) return first.row > second.row;
	return first.column > second.column;
}

<*
 The name of a field that a number stands for.
*>
fn String? field_name_of(ts_query::Query* query, uint field_id)
{
	return query.language.field_name((ushort)field_id);
}

<*
 The field that a node stands in, it is empty when the node has no
 field or when it has no parent that can be seen.
*>
fn String? field_name_for_node(ts_node::Node node)
{
	if (try ts_node::Node parent = node.parent())
	{
		sz count = parent.child_count();
		for (sz i = 0; i < count; i++)
		{
			if (try ts_node::Node child = parent.child(i))
			{
				if (!child.eq(node)) continue;
				return parent.field_name_for_child(i);
			}
		}
	}
	return NOT_FOUND~;
}

<*
 The text of a capture of a match, it is empty when the match does not
 hold the capture.
*>
fn String? QueryCursor.capture_text(&self, uint capture_id, MatchState* state)
{
	for (sz i = 0; i < state.nodes.len(); i++)
	{
		if (state.ids.get_ref(i)[0] != capture_id) continue;
		return node_text(state.nodes.get_ref(i)[0]);
	}
	return NOT_FOUND~;
}

<*
 Prepare a cursor that does not run a query yet.
*>
fn QueryCursor query_cursor_new()
{
	QueryCursor cursor;
	cursor.query = null;
	cursor.root = ts_node::node_null();
	cursor.matches.init(mem, 16);
	cursor.captures.init(mem, 32);
	cursor.visible.init(mem, 32);
	cursor.scratch.init(mem, 16);
	cursor.state.init();
	cursor.match_position = 0;
	cursor.capture_match_position = 0;
	cursor.capture_position = 0;
	cursor.match_limit = NO_LIMIT;
	cursor.exceeded_limit = false;
	cursor.stopped = false;
	cursor.start_byte = 0;
	cursor.end_byte = NO_LIMIT;
	cursor.start_point = (ts_lexer::Point){};
	cursor.end_point = (ts_lexer::Point){ .row = NO_LIMIT, .column = NO_LIMIT };
	cursor.has_byte_range = false;
	cursor.has_point_range = false;
	return cursor;
}

<*
 Throw the cursor and everything that it holds away.
*>
fn void QueryCursor.release(&self)
{
	self.matches.free();
	self.captures.free();
	self.visible.free();
	self.scratch.free();
	self.state.free();
	self.query = null;
}

<*
 True when the node lies inside the range that the cursor works in.
*>
fn bool QueryCursor.in_range(&self, ts_node::Node node)
{
	if (self.has_byte_range)
	{
		if (node.end_byte() <= self.start_byte) return false;
		if (node.start_byte() >= self.end_byte) return false;
	}
	if (self.has_point_range)
	{
		if (!point_after(node.end_point(), self.start_point)) return false;
		if (point_after(node.start_point(), self.end_point)) return false;
	}
	return true;
}

<*
 True when the symbol of a step is the symbol of a node.
*>
fn bool QueryCursor.symbol_matches(&self, ts_query::QueryStep* step, ts_node::Node node)
{
	switch (step.kind)
	{
		case ts_query::STEP_WILDCARD:
		case ts_query::STEP_ALTERNATION:
			return true;
		case ts_query::STEP_NAMED_WILDCARD:
			return node.is_named();
		case ts_query::STEP_NAMED:
		case ts_query::STEP_ANONYMOUS:
		{
			ushort symbol = node.symbol();
			if (step.is_supertype)
			{
				ushort[] subtypes = self.query.language.subtypes(step.symbol);
				for (sz i = 0; i < subtypes.len; i++)
				{
					if (subtypes[i] == symbol) return true;
				}
				return false;
			}
			return symbol == step.symbol;
		}
	}
	return false;
}

<*
 True when the node has no child in the field that a step forbids.
*>
fn bool QueryCursor.negated_fields_ok(&self, ts_query::QueryStep* step, ts_node::Node node)
{
	for (uint i = 0; i < step.negated_count; i++)
	{
		uint field_id = self.query.negated_links.get_ref((sz)(step.negated_first + i))[0];
		String name = field_name_of(self.query, field_id) ?? "";
		if (name.len == 0) continue;
		sz count = node.child_count();
		for (sz j = 0; j < count; j++)
		{
			if (try ts_node::Node child = node.child(j))
			{
				if (try String child_field = node.field_name_for_child(j))
				{
					if (child_field.compare_to(name) == 0) return false;
				}
			}
		}
	}
	return true;
}

<*
 True when the node stands in the field that a step asks for.
*>
fn bool QueryCursor.field_matches(&self, ts_query::QueryStep* step, ts_node::Node parent, sz index)
{
	String expected = field_name_of(self.query, step.field_id) ?? "";
	if (expected.len == 0) return false;
	if (try String actual = parent.field_name_for_child(index))
	{
		return actual.compare_to(expected) == 0;
	}
	return false;
}

<*
 True when the node stands in the field that a step asks for, the
 parent of the node is looked up in the tree.
*>
fn bool QueryCursor.field_matches_node(&self, ts_query::QueryStep* step, ts_node::Node node)
{
	String expected = field_name_of(self.query, step.field_id) ?? "";
	if (expected.len == 0) return false;
	if (try String actual = field_name_for_node(node))
	{
		return actual.compare_to(expected) == 0;
	}
	return false;
}

<*
 True when a step may match a node at the given place of a parent.
 The anchor of a step marks the first child of the parent, the anchor
 behind a step marks the neighbour of the step that came before it.
*>
fn bool QueryCursor.step_matches(&self, ts_query::QueryStep* step, ts_node::Node parent, ts_node::Node node, sz index, sz prev_index)
{
	if (!self.symbol_matches(step, node)) return false;
	if (step.field_id != 0)
	{
		if (!self.field_matches(step, parent, index)) return false;
	}
	if (step.anchor_before)
	{
		if (prev_index < 0)
		{
			if (index != 0) return false;
		}
		else if (index != prev_index + 1)
		{
			return false;
		}
	}
	return true;
}

<*
 True when the node is the last child with a name of its parent.
*>
fn bool QueryCursor.is_last_named_child(&self, ts_node::Node[] nodes, sz index)
{
	for (sz i = index + 1; i < nodes.len; i++)
	{
		if (nodes[i].is_named()) return false;
	}
	return true;
}

<*
 Match a step against a node. The children of the node must match the
 children of the step and the step takes the node with its captures.
*>
fn bool QueryCursor.match_step_node(&self, ts_query::QueryStep* step, ts_node::Node node, ts_node::Node* parent, sz index, MatchState* state)
{
	if (!self.symbol_matches(step, node)) return false;
	if (!self.negated_fields_ok(step, node)) return false;
	if (step.field_id != 0)
	{
		if (parent != null)
		{
			if (!self.field_matches(step, *parent, index)) return false;
		}
		else if (!self.field_matches_node(step, node))
		{
			return false;
		}
	}
	if (step.child_count > 0)
	{
		List{ts_node::Node} children;
		children.init(mem, 8);
		defer children.free();
		sz count = node.child_count();
		for (sz i = 0; i < count; i++)
		{
			if (try ts_node::Node child = node.child(i)) children.push(child);
		}
		if (!self.match_sequence(step.child_first, step.child_count, 0, node, children.array_view(), 0, -1, state)) return false;
	}
	for (uint i = 0; i < step.capture_count; i++)
	{
		uint capture_id = self.query.capture_links.get_ref((sz)(step.capture_first + i))[0];
		state.push(node, capture_id);
	}
	return true;
}

<*
 Match a step against a node, an alternation tries every branch.
*>
fn bool QueryCursor.match_step(&self, uint step_index, ts_node::Node node, ts_node::Node* parent, sz index, MatchState* state)
{
	ts_query::QueryStep* step = self.query.steps.get_ref((sz)step_index);
	if (step.kind == ts_query::STEP_ALTERNATION)
	{
		for (uint i = 0; i < step.alternative_count; i++)
		{
			uint branch = self.query.alternative_links.get_ref((sz)(step.alternative_first + i))[0];
			uint mark = state.mark();
			if (self.match_step(branch, node, parent, index, state))
			{
				// The captures of the alternation take the node that
				// one of the branches matched.
				for (uint j = 0; j < step.capture_count; j++)
				{
					uint capture_id = self.query.capture_links.get_ref((sz)(step.capture_first + j))[0];
					state.push(node, capture_id);
				}
				return true;
			}
			state.rollback(mark);
		}
		return false;
	}
	return self.match_step_node(step, node, parent, index, state);
}

<*
 Match the steps of a sequence against the children of a parent. The
 sequence ends when every step of it has matched.
*>
fn bool QueryCursor.match_sequence(&self, uint steps_first, uint steps_count, uint si, ts_node::Node parent, ts_node::Node[] nodes, sz ni, sz prev_index, MatchState* state)
{
	if (si >= steps_count)
	{
		if (prev_index >= 0 && steps_count > 0)
		{
			uint last = self.query.child_links.get_ref((sz)(steps_first + steps_count - 1))[0];
			if (self.query.steps.get_ref(last).anchor_after)
			{
				if (!self.is_last_named_child(nodes, prev_index)) return false;
			}
		}
		return true;
	}
	uint step_index = self.query.child_links.get_ref((sz)(steps_first + si))[0];
	ts_query::QueryStep* step = self.query.steps.get_ref((sz)step_index);
	switch (step.quantifier)
	{
		case ts_query::QUANTIFIER_NONE:
			return self.match_repeat(steps_first, steps_count, si, parent, nodes, ni, prev_index, state, 0, 1, 1);
		case ts_query::QUANTIFIER_OPTIONAL:
			return self.match_repeat(steps_first, steps_count, si, parent, nodes, ni, prev_index, state, 0, 0, 1);
		case ts_query::QUANTIFIER_STAR:
			return self.match_repeat(steps_first, steps_count, si, parent, nodes, ni, prev_index, state, 0, 0, NO_LIMIT);
		case ts_query::QUANTIFIER_PLUS:
			return self.match_repeat(steps_first, steps_count, si, parent, nodes, ni, prev_index, state, 0, 1, NO_LIMIT);
	}
	return false;
}

<*
 Match a step that may show up more than once. The step takes as many
 nodes as it can and it gives the nodes back when the rest of the
 sequence does not hold.
*>
fn bool QueryCursor.match_repeat(&self, uint steps_first, uint steps_count, uint si, ts_node::Node parent, ts_node::Node[] nodes, sz ni, sz prev_index, MatchState* state, uint count, uint min_count, uint max_count)
{
	uint step_index = self.query.child_links.get_ref((sz)(steps_first + si))[0];
	ts_query::QueryStep* step = self.query.steps.get_ref((sz)step_index);
	if (count < max_count)
	{
		for (sz j = ni; j < nodes.len; j++)
		{
			if (!self.step_matches(step, parent, nodes[j], j, prev_index)) continue;
			uint mark = state.mark();
			if (!self.match_step(step_index, nodes[j], &parent, j, state))
			{
				state.rollback(mark);
				continue;
			}
			if (self.match_repeat(steps_first, steps_count, si, parent, nodes, j + 1, j, state, count + 1, min_count, max_count)) return true;
			state.rollback(mark);
			break;
		}
	}
	if (count < min_count) return false;
	return self.match_sequence(steps_first, steps_count, si + 1, parent, nodes, ni, prev_index, state);
}

<*
 Run the predicates of a pattern against a match.
*>
fn bool QueryCursor.predicates_hold(&self, uint pattern_index, MatchState* state)
{
	ts_query::QueryPattern* pattern = self.query.patterns.get_ref((sz)pattern_index);
	for (uint i = 0; i < pattern.predicate_count; i++)
	{
		ts_query::QueryPredicate* predicate = self.query.predicates.get_ref((sz)(pattern.predicate_first + i));
		if (!self.predicate_holds(predicate, state)) return false;
	}
	return true;
}

<*
 Run one predicate against a match. A predicate that the cursor does not
 know always holds.
*>
fn bool QueryCursor.predicate_holds(&self, ts_query::QueryPredicate* predicate, MatchState* state)
{
	if (predicate.args.len < 2) return true;
	String name = predicate.name;
	ts_query::QueryPredicateArg first = predicate.args[0];
	if (!first.is_capture) return true;

	bool is_eq = name.compare_to("eq?") == 0;
	bool is_not_eq = name.compare_to("not-eq?") == 0;
	bool is_any_of = name.compare_to("any-of?") == 0;
	bool is_not_any_of = name.compare_to("not-any-of?") == 0;
	bool is_match = name.compare_to("match?") == 0;
	if (!is_eq && !is_not_eq && !is_any_of && !is_not_any_of && !is_match) return true;

	if (is_any_of || is_not_any_of)
	{
		if (try String left = self.capture_text(first.capture_id, state))
		{
			bool found = false;
			for (usz i = 1; i < predicate.args.len; i++)
			{
				ts_query::QueryPredicateArg arg = predicate.args[i];
				if (arg.is_capture) continue;
				String text = arg.literal;
				if (text.compare_to(left) == 0)
				{
					found = true;
					break;
				}
			}
			return is_not_any_of ? !found : found;
		}
		return true;
	}

	if (try String left = self.capture_text(first.capture_id, state))
	{
		ts_query::QueryPredicateArg second = predicate.args[1];
		String right;
		if (second.is_capture)
		{
			if (try String text = self.capture_text(second.capture_id, state))
			{
				right = text;
			}
			else
			{
				return true;
			}
		}
		else
		{
			right = second.literal;
		}
		if (is_match)
		{
			// The pattern of the predicate is a regular expression, it was
			// compiled when the query was made.
			if (predicate.regex_index == ts_query::NO_REGEX) return true;
			ts_regex::Regex* regex = self.query.regexes.get_ref((sz)predicate.regex_index);
			return ts_regex::regex_search(regex, left);
		}
		bool equal = left.compare_to(right) == 0;
		return is_not_eq ? !equal : equal;
	}
	return true;
}

<*
 True when the node is the first child of its parent.
*>
fn bool QueryCursor.is_first_child(&self, ts_node::Node node)
{
	if (try ts_node::Node parent = node.parent())
	{
		if (try ts_node::Node first = parent.child(0))
		{
			return first.eq(node);
		}
	}
	return false;
}

<*
 Match a pattern against a node. The first step of the pattern must
 match the node and the other steps must match the siblings that come
 after it.
*>
fn bool QueryCursor.match_pattern(&self, uint pattern_index, ts_node::Node node, MatchState* state)
{
	ts_query::QueryPattern* pattern = self.query.patterns.get_ref((sz)pattern_index);
	if (pattern.root_count == 0) return false;
	uint first_step = self.query.root_links.get_ref((sz)pattern.root_first)[0];
	ts_query::QueryStep* step = self.query.steps.get_ref((sz)first_step);
	if (step.anchor_before && !self.is_first_child(node)) return false;
	if (!self.match_step(first_step, node, null, -1, state)) return false;
	if (pattern.root_count == 1) return self.predicates_hold(pattern_index, state);

	if (try ts_node::Node parent = node.parent())
	{
		List{ts_node::Node} siblings;
		siblings.init(mem, 8);
		defer siblings.free();
		sz count = parent.child_count();
		sz index = -1;
		for (sz i = 0; i < count; i++)
		{
			if (try ts_node::Node child = parent.child(i))
			{
				if (child.eq(node)) index = (sz)siblings.len();
				siblings.push(child);
			}
		}
		if (index < 0) return false;
		if (!self.match_sequence(pattern.root_first + 1, pattern.root_count - 1, 0, parent, siblings.array_view(), index + 1, index, state)) return false;
		return self.predicates_hold(pattern_index, state);
	}
	return false;
}

<*
 True when the capture of a node stands before the other capture.
*>
fn bool capture_before(MatchState* state, sz first, sz second)
{
	ts_node::Node* one = state.nodes.get_ref(first);
	ts_node::Node* two = state.nodes.get_ref(second);
	if (one.start_byte() != two.start_byte()) return one.start_byte() < two.start_byte();
	return one.end_byte() > two.end_byte();
}

<*
 Keep a match that was found.
*>
fn void QueryCursor.store_match(&self, uint pattern_index, MatchState* state)
{
	uint count = (uint)state.nodes.len();
	List{sz} order;
	order.init(mem, (sz)count);
	defer order.free();
	for (sz i = 0; i < (sz)count; i++) order.push((sz)i);
	for (sz i = 1; i < order.len(); i++)
	{
		sz current = order.get_ref(i)[0];
		sz j = i;
		while (j > 0 && capture_before(state, current, order.get_ref(j - 1)[0]))
		{
			order.set_at(j, order.get_ref(j - 1)[0]);
			j--;
		}
		order.set_at(j, current);
	}

	uint first = (uint)self.captures.len();
	for (sz i = 0; i < order.len(); i++)
	{
		sz index = order.get_ref(i)[0];
		ts_query_cursor::QueryCapture capture;
		capture.index = state.ids.get_ref(index)[0];
		capture.node = state.nodes.get_ref(index)[0];
		self.captures.push(capture);
	}
	ts_query_cursor::StoredMatch stored;
	stored.pattern_index = pattern_index;
	stored.capture_first = first;
	stored.capture_count = count;
	self.matches.push(stored);
}

<*
 Walk the tree and match every pattern at every node.
*>
fn void QueryCursor.visit(&self, ts_node::Node node)
{
	List{ts_node::Node} stack;
	stack.init(mem, 32);
	defer stack.free();
	List{ts_node::Node} children;
	children.init(mem, 8);
	defer children.free();
	stack.push(node);

	while (stack.len())
	{
		sz top = (sz)stack.len() - 1;
		ts_node::Node current = stack.get_ref(top)[0];
		stack.remove_at(top);
		if (self.stopped) return;
		if (!self.in_range(current)) continue;

		for (uint i = 0; i < self.query.patterns.len(); i++)
		{
			ts_query::QueryPattern* pattern = self.query.patterns.get_ref(i);
			if (pattern.disabled) continue;
			self.state.clear();
			if (!self.match_pattern(i, current, &self.state)) continue;
			if (self.matches.len() + 1 > (sz)self.match_limit)
			{
				self.exceeded_limit = true;
				self.stopped = true;
				return;
			}
			self.store_match(i, &self.state);
		}

		// The children are put on the stack in the reverse order so that
		// they are visited in the order of the text.
		children.clear();
		current.visible_children_with(&children, &self.scratch);
		for (sz i = children.len(); i > 0; i--)
		{
			stack.push(children.get_ref(i - 1)[0]);
		}
	}
}
<*
 Run a query against a node. The query and the tree must stay alive as
 long as the cursor holds the matches.
*>
fn void QueryCursor.exec(&self, ts_query::Query* query, ts_node::Node node)
{
	self.query = query;
	self.root = node;
	self.matches.clear();
	self.captures.clear();
	self.visible.clear();
	self.match_position = 0;
	self.capture_match_position = 0;
	self.capture_position = 0;
	self.exceeded_limit = false;
	self.stopped = false;
	if (!query) return;
	self.visit(node);
}

<*
 The next match of the query. The function returns false when there is
 no match left.
*>
fn bool QueryCursor.next_match(&self, QueryMatch* match)
{
	while (self.match_position < self.matches.len())
	{
		ts_query_cursor::StoredMatch* stored = self.matches.get_ref((sz)self.match_position);
		self.match_position++;
		self.visible.clear();
		for (uint i = 0; i < stored.capture_count; i++)
		{
			ts_query_cursor::QueryCapture* capture = self.captures.get_ref((sz)(stored.capture_first + i));
			if (!self.query.is_capture_enabled(capture.index)) continue;
			self.visible.push(*capture);
		}
		match.pattern_index = stored.pattern_index;
		match.capture_count = (uint)self.visible.len();
		match.captures = self.visible.array_view();
		return true;
	}
	return false;
}

<*
 The next capture of the query. The captures come one by one, they run
 over the matches without a break. The index that the function writes
 is the place of the capture inside its match.

 The function returns false when there is no capture left.
*>
fn bool QueryCursor.next_capture(&self, ts_query_cursor::QueryCapture* capture, uint* capture_index)
{
	while (self.capture_match_position < self.matches.len())
	{
		ts_query_cursor::StoredMatch* stored = self.matches.get_ref((sz)self.capture_match_position);
		while (self.capture_position < stored.capture_count)
		{
			uint index = stored.capture_first + self.capture_position;
			self.capture_position++;
			ts_query_cursor::QueryCapture* current = self.captures.get_ref((sz)index);
			if (!self.query.is_capture_enabled(current.index)) continue;
			*capture = *current;
			if (capture_index) *capture_index = self.capture_position - 1;
			return true;
		}
		self.capture_match_position++;
		self.capture_position = 0;
	}
	return false;
}

<*
 The number of matches that the cursor may keep. The cursor stops when
 it holds that many matches.
*>
fn void QueryCursor.set_match_limit(&self, uint limit)
{
	self.match_limit = limit;
}

<*
 True when the cursor stopped because it held as many matches as the
 limit allows.
*>
fn bool QueryCursor.did_exceed_match_limit(&self) => self.exceeded_limit;

<*
 Only the nodes that touch the range of bytes take part in the query.
*>
fn void QueryCursor.set_byte_range(&self, uint start_byte, uint end_byte)
{
	self.start_byte = start_byte;
	self.end_byte = end_byte;
	self.has_byte_range = true;
}

<*
 Only the nodes that touch the range of points take part in the query.
*>
fn void QueryCursor.set_point_range(&self, ts_lexer::Point start, ts_lexer::Point end)
{
	self.start_point = start;
	self.end_point = end;
	self.has_point_range = true;
}
