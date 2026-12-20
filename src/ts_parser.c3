<*
 Module ts_parser:

 The LR parser of the runtime. The parser keeps a stack of subtrees, looks
 the actions of the current state up in the tables of the grammar and
 applies them until the input is consumed.

 The runtime runs a single parse version, the grammars that are supported
 do not need the parallel versions of the C runtime.
*>
module ts_parser;
import std::collections::list;
import std::core::mem;
import std::time;
import std::time::clock;
import ts_abi;
import ts_language;
import ts_lexer;
import ts_subtree;
import ts_tree;

<*
 The state that the parser uses when it cannot make progress, the tables
 of a grammar hold a recover action for it.
*>
const uint ERROR_STATE = 0;

<*
 The state that every parse starts in.
*>
const ushort INITIAL_STATE = 1;

<*
 The number of missing tokens that the parser may insert for one token.
 The limit keeps a broken grammar from looping forever.
*>
const uint MAX_MISSING_TOKENS = 8;

<*
 The size of the buffer that holds the state of the external scanner.
*>
const uint SCANNER_BUFFER_SIZE = 1024;

<*
 The number of operations between two reads of the clock. The clock is
 not free, the parse only looks at it from time to time.
*>
const uint TIMEOUT_CHECK_INTERVAL = 256;

<*
 The lex state that marks the end of a non terminal extra. A grammar that
 holds an extra that is a rule of its own uses it, the parser reduces the
 rule of the extra without a token when it meets it.
*>
const ushort NO_LEX_STATE = 0xFFFF;

<*
 A token of an old tree that the parser can use again.
*>
struct ReusableToken
{
	ushort symbol;
	uint start_byte;
	uint end_byte;
	Point start_point;
	Point end_point;
}

<*
 One entry of the parse stack, the state is the state that follows the
 subtree.
*>
struct StackEntry
{
	sz subtree;
	ushort state;
}

<*
 The parser of the runtime. The parser is a value, it must not be copied.
*>
struct Parser
{
	ts_language::Language language;
	ts_lexer::Lexer lexer;
	List{StackEntry} stack;
	List{sz} pending_errors;
	List{sz} scratch;
	List{sz} extras;
	List{sz} children;
	List{StackEntry} saved_stack;
	List{ts_language::Action} reduce_candidates;
	List{ts_language::Action} candidates;
	List{ReusableToken} reusable;
	List{sz} conflict_choices;
	List{sz} conflict_counts;
	List{sz} best_path;
	sz conflict_index;
	ushort last_conflict_state;
	ushort last_conflict_symbol;
	sz unresolved_conflict;
	sz unresolved_count;
	bool unresolved;
	uint skip_position;
	uint missing_count;
	sz saved_node_count;
	sz saved_link_count;
	void* scanner_payload;
	bool scanner_ready;
	uint timeout_micros;
	uint operation_limit;
	uint operation_count;
	bool timed_out;
	bool limit_reached;
	Clock start_clock;
	char[SCANNER_BUFFER_SIZE] scanner_buffer;
	uint scanner_buffer_len;
}

<*
 Prepare a parser for a grammar.
*>
fn void Parser.init(&self, ts_language::Language language)
{
	self.language = language;
	self.stack.init(mem, 32);
	self.pending_errors.init(mem, 8);
	self.scratch.init(mem, 8);
	self.extras.init(mem, 8);
	self.children.init(mem, 8);
	self.saved_stack.init(mem, 32);
	self.reduce_candidates.init(mem, 8);
	self.candidates.init(mem, 8);
	self.reusable.init(mem, 32);
	self.conflict_choices.init(mem, 8);
	self.conflict_counts.init(mem, 8);
	self.best_path.init(mem, 8);
	self.conflict_index = 0;
	self.last_conflict_state = 0;
	self.last_conflict_symbol = 0;
	self.unresolved = false;
	self.unresolved_conflict = 0;
	self.unresolved_count = 0;
	self.skip_position = 0;
	self.missing_count = 0;
	self.scanner_payload = null;
	self.scanner_ready = false;
	self.scanner_buffer_len = 0;
	self.timeout_micros = 0;
	self.operation_limit = 0;
	self.operation_count = 0;
	self.timed_out = false;
	self.limit_reached = false;
	self.start_clock = clock::now();
	self.lexer.init("");
}

<*
 Release the parser and everything it still holds.
*>
fn void Parser.release(&self)
{
	self.stack.free();
	self.pending_errors.free();
	self.scratch.free();
	self.extras.free();
	self.children.free();
	self.saved_stack.free();
	self.reduce_candidates.free();
	self.candidates.free();
	self.reusable.free();
	self.conflict_choices.free();
	self.conflict_counts.free();
	self.best_path.free();
	self.destroy_scanner();
	self.lexer.release();
}

<*
 Create the payload of the external scanner of the grammar.
*>
fn void Parser.create_scanner(&self)
{
	self.destroy_scanner();
	self.scanner_ready = false;
	if (!self.language.raw.external_scanner_create) return;
	// The payload of a scanner may be empty, the scanner itself decides
	// whether it needs a state of its own.
	self.scanner_payload = self.language.raw.external_scanner_create();
	self.scanner_ready = true;
}

<*
 Release the payload of the external scanner.
*>
fn void Parser.destroy_scanner(&self)
{
	if (!self.scanner_payload) return;
	if (self.language.raw.external_scanner_destroy)
	{
		self.language.raw.external_scanner_destroy(self.scanner_payload);
	}
	self.scanner_payload = null;
}

<*
 Keep the state of the external scanner with the node that was made with
 it. The state belongs to the tree.
*>
fn void Parser.save_scanner_state(&self, ts_tree::Tree* tree, sz index)
{
	if (!self.scanner_ready) return;
	if (!self.language.raw.external_scanner_serialize) return;
	uint len = self.language.raw.external_scanner_serialize(self.scanner_payload, &self.scanner_buffer[0]);
	if (len > SCANNER_BUFFER_SIZE) len = SCANNER_BUFFER_SIZE;
	self.scanner_buffer_len = len;
	ts_subtree::Subtree* node = tree.nodes.get_ref(index);
	node.scanner_state_len = len;
	if (!len) return;
	node.scanner_state_offset = tree.add_scanner_state(self.scanner_buffer[0..len - 1]);
}

<*
 Give the external scanner the state that a node holds.
*>
fn void Parser.restore_scanner_state(&self, ts_tree::Tree* tree, sz index)
{
	if (!self.scanner_ready) return;
	if (!self.language.raw.external_scanner_deserialize) return;
	ts_subtree::Subtree* node = tree.nodes.get_ref(index);
	if (!node.scanner_state_len) return;
	char[] state = tree.scanner_state(index);
	self.language.raw.external_scanner_deserialize(self.scanner_payload, &state[0], node.scanner_state_len);
}

<*
 Give the external scanner the state that the stack sees. The state
 belongs to the last external token on the stack.
*>
fn void Parser.restore_scanner_state_from_stack(&self, ts_tree::Tree* tree)
{
	if (!self.scanner_ready) return;
	for (sz i = (sz)self.stack.len(); i > 0; i--)
	{
		sz index = self.stack[i - 1].subtree;
		if (index == ts_subtree::NO_NODE) continue;
		ts_subtree::Subtree* node = tree.nodes.get_ref(index);
		if (!node.scanner_state_len) continue;
		self.restore_scanner_state(tree, index);
		return;
	}
}

<*
 Collect the tokens of the old tree that the change did not touch.
 Those tokens can be used again when the text is parsed a second time.
*>
fn void Parser.collect_reusable_tokens(&self, ts_tree::Tree* old_tree)
{
	self.reusable.clear();
	if (!old_tree) return;
	for (sz i = 0; i < (sz)old_tree.nodes.len(); i++)
	{
		ts_subtree::Subtree* node = old_tree.nodes.get_ref(i);
		if (node.child_count > 0) continue;
		if (node.has_changes) continue;
		if (node.missing) continue;
		if (node.scanner_state_len) continue;
		if (node.symbol == ts_abi::TS_BUILTIN_SYM_ERROR) continue;
		if (node.symbol == ts_abi::TS_BUILTIN_SYM_ERROR_REPEAT) continue;
		if (node.end_byte <= node.start_byte) continue;
		ReusableToken token;
		token.symbol = node.symbol;
		token.start_byte = node.start_byte;
		token.end_byte = node.end_byte;
		token.start_point = node.start_point;
		token.end_point = node.end_point;
		self.reusable.push(token);
	}
	self.sort_reusable_tokens();
}

<*
 Put the tokens in the order of their place in the text, the search for a
 token needs that order.
*>
fn void Parser.sort_reusable_tokens(&self)
{
	for (sz i = 1; i < (sz)self.reusable.len(); i++)
	{
		ReusableToken token = self.reusable[i];
		sz j = i;
		while (j > 0 && self.reusable[j - 1].start_byte > token.start_byte)
		{
			self.reusable[j] = self.reusable[j - 1];
			j--;
		}
		self.reusable[j] = token;
	}
}

<*
 Find the token of the old tree that starts at the given place. The token
 is only used when the state of the parser has an action for it.
*>
fn bool Parser.find_reusable_token(&self, uint start_byte, ushort state, ReusableToken* result)
{
	sz low = 0;
	sz high = (sz)self.reusable.len();
	while (low < high)
	{
		sz middle = (low + high) / 2;
		if (self.reusable.get_ref(middle).start_byte < start_byte)
		{
			low = middle + 1;
		}
		else
		{
			high = middle;
		}
	}
	if (low >= (sz)self.reusable.len()) return false;
	ReusableToken* token = self.reusable.get_ref(low);
	if (token.start_byte != start_byte) return false;
	if (!self.language.table_entry(state, token.symbol).action_count) return false;
	*result = *token;
	return true;
}

<*
 Try the next way of solving the conflicts. The function returns false
 when every way was tried.
*>
fn bool Parser.advance_conflict_choice(&self)
{
	for (sz i = (sz)self.conflict_choices.len(); i > 0; i--)
	{
		sz* count = self.conflict_counts.get_ref(i - 1);
		sz* choice = self.conflict_choices.get_ref(i - 1);
		if (*choice + 1 < *count)
		{
			*choice = *choice + 1;
			while ((sz)self.conflict_choices.len() > i)
			{
				self.conflict_choices.remove_at(self.conflict_choices.len() - 1);
				self.conflict_counts.remove_at(self.conflict_counts.len() - 1);
			}
			return true;
		}
	}
	return false;
}

<*
 True when there is another way of solving the conflicts that was not
 tried yet.
*>
fn bool Parser.can_advance_conflict_choice(&self)
{
	for (sz i = (sz)self.conflict_choices.len(); i > 0; i--)
	{
		sz* count = self.conflict_counts.get_ref(i - 1);
		sz* choice = self.conflict_choices.get_ref(i - 1);
		if (*choice + 1 < *count) return true;
	}
	return false;
}

<*
 Parse the text and solve the conflicts of the grammar. A grammar can give
 more than one way to go on, the parser tries the ways one by one and keeps
 the tree that has no errors and the fewest nodes.

 This is the same idea as the versions of the C runtime, the branches are
 tried one after the other instead of at the same time.
*>
fn ts_tree::Tree? Parser.parse_with_conflicts(&self, char[] source)
{
	self.conflict_choices.clear();
	self.conflict_counts.clear();
	self.best_path.clear();
	bool found = false;
	uint best_count = 0;
	while (true)
	{
		self.conflict_index = 0;
		self.last_conflict_state = 0;
		self.last_conflict_symbol = 0;
		self.unresolved = false;
		ts_tree::Tree? result = self.run(source);
		if (self.unresolved)
		{
			// The branch needs a choice for the conflict.
			sz index = self.unresolved_conflict;
			while ((sz)self.conflict_choices.len() > index)
			{
				self.conflict_choices.remove_at(self.conflict_choices.len() - 1);
				self.conflict_counts.remove_at(self.conflict_counts.len() - 1);
			}
			self.conflict_choices.push(0);
			self.conflict_counts.push(self.unresolved_count);
			continue;
		}
		bool more = self.can_advance_conflict_choice();
		if (try ts_tree::Tree tree = result)
		{
			bool is_best = !tree.has_error();
			if (is_best && found)
			{
				is_best = tree.visible_node_count() < best_count;
			}
			if (is_best)
			{
				found = true;
				best_count = tree.visible_node_count();
				self.best_path.clear();
				foreach (sz choice : self.conflict_choices.array_view()) self.best_path.push(choice);
			}
			if (!more)
			{
				// This is the last branch. When it is the best one the
				// tree is the answer, when it is not the best one the
				// best branch is parsed again below.
				if (is_best || !found) return tree;
				tree.release();
				break;
			}
			tree.release();
		}
		if (!more) break;
		self.advance_conflict_choice();
	}

	// The branch that gave the best tree is parsed again to give the
	// tree itself.
	if (!found) return NOT_FOUND~;
	self.conflict_choices.clear();
	foreach (sz choice : self.best_path.array_view()) self.conflict_choices.push(choice);
	self.conflict_counts.clear();
	self.conflict_index = 0;
	self.last_conflict_state = 0;
	self.last_conflict_symbol = 0;
	self.unresolved = false;
	return self.run(source);
}

<*
 The state of the top of the stack.
*>
fn ushort Parser.top_state(&self)
{
	if (!self.stack.len()) return INITIAL_STATE;
	return self.stack[self.stack.len() - 1].state;
}

<*
 The byte offset where the next token starts.
*>
fn uint Parser.stack_position(&self, ts_tree::Tree* tree)
{
	for (sz i = (sz)self.stack.len(); i > 0; i--)
	{
		sz subtree = self.stack[i - 1].subtree;
		if (subtree != ts_subtree::NO_NODE) return tree.nodes.get_ref(subtree).end_byte;
	}
	return 0;
}

<*
 Put a subtree on the stack.
*>
fn void Parser.push(&self, sz subtree, ushort state)
{
	self.stack.push((StackEntry){ .subtree = subtree, .state = state });
}

<*
 Take the entries off the stack that are above the given depth.
*>
fn void Parser.truncate(&self, sz depth)
{
	while ((sz)self.stack.len() > depth)
	{
		self.stack.remove_at(self.stack.len() - 1);
	}
}

<*
 Remember a token that could not be used, the tokens end up in an error
 node when the parse finishes.
*>
fn void Parser.push_pending_error(&self, sz subtree)
{
	self.pending_errors.push(subtree);
}

<*
 Turn the token that the lexer just scanned into a leaf node.
*>
fn sz Parser.make_leaf(&self, ts_tree::Tree* tree)
{
	return tree.add_leaf(self.lexer.data.result_symbol, self.lexer.token_start_byte, self.lexer.token_end_byte, self.lexer.token_start_point, self.lexer.token_end_point);
}

<*
 A grammar can hold keywords, the words that stand for a token of their
 own when the grammar wants them. The word token of the grammar holds
 the words, the keyword lexer of the grammar reads the same text again
 and tells when the word is a keyword. A keyword is only used when the
 state of the parser knows it, otherwise the word is kept.
*>
fn sz Parser.make_keyword_leaf(&self, ts_tree::Tree* tree, ushort state)
{
	uint start_byte = self.lexer.token_start_byte;
	uint end_byte = self.lexer.token_end_byte;
	Point start_point = self.lexer.token_start_point;
	Point end_point = self.lexer.token_end_point;
	ushort symbol = self.lexer.data.result_symbol;
	ushort word = self.language.raw.keyword_capture_token;
	if (word && symbol == word && self.language.raw.keyword_lex_fn)
	{
		// The keyword lexer reads the text of the word again, it starts
		// at the place where the word starts.
		self.lexer.reset(start_byte);
		self.lexer.start();
		bool is_keyword = self.language.raw.keyword_lex_fn(&self.lexer.data, 0);
		if (is_keyword
			&& self.lexer.token_end_byte == end_byte
			&& (self.language.has_actions(state, self.lexer.data.result_symbol)
				|| self.language.is_reserved_word(state, self.lexer.data.result_symbol)))
		{
			symbol = self.lexer.data.result_symbol;
		}
	}
	sz leaf = tree.add_leaf(symbol, start_byte, end_byte, start_point, end_point);
	if (symbol != word && word) tree.nodes.get_ref(leaf).is_keyword = true;
	return leaf;
}

<*
 The ways that the parser can go on, they come from the actions of a
 table entry. An action that only repeats does not move the parser
 forward and is left out.
*>
fn void Parser.collect_candidates(&self, ts_language::TableEntry entry)
{
	self.candidates.clear();
	for (uint i = 0; i < entry.action_count; i++)
	{
		ts_language::Action candidate = self.language.action(entry, i);
		if (candidate.type == ts_abi::TS_ACTION_SHIFT && candidate.repetition) continue;
		self.candidates.push(candidate);
	}
}

<*
 The parser stands at the end of a non terminal extra, the rule of the
 extra is reduced without a token. The table of the state holds the
 action under the end of the input.
*>
fn bool Parser.reduce_extra(&self, ts_tree::Tree* tree, ushort state)
{
	ts_language::TableEntry entry = self.language.table_entry(state, ts_abi::TS_BUILTIN_SYM_END);
	for (uint i = 0; i < entry.action_count; i++)
	{
		ts_language::Action action = self.language.action(entry, i);
		if (action.type != ts_abi::TS_ACTION_REDUCE) continue;
		self.reduce(tree, action, true);
		return true;
	}
	return false;
}

<*
 Scan the next token.
*>
fn sz Parser.lex(&self, ts_tree::Tree* tree, ushort state)
{
	uint start_byte = self.stack_position(tree);
	if (self.skip_position > start_byte) start_byte = self.skip_position;
	ushort lex_state = self.language.lex_state(state);

	// A lex state of 0xffff marks the end of a non terminal extra, the
	// parser has to reduce the rule of the extra without a token.
	if (lex_state == NO_LEX_STATE) return ts_subtree::NO_NODE;

	// A token of the old tree that the change did not touch is used
	// again, the lexer does not have to read the text a second time.
	ReusableToken reusable;
	if (self.find_reusable_token(start_byte, state, &reusable))
	{
		return tree.add_leaf(reusable.symbol, reusable.start_byte, reusable.end_byte, reusable.start_point, reusable.end_point);
	}

	self.lexer.reset(start_byte);
	self.lexer.start();
	ushort external_lex_state = self.language.external_lex_state(state);

	// The external scanner gets the first chance when the state allows
	// external tokens, the generated lexer takes over when the scanner
	// does not find anything.
	if (external_lex_state && self.scanner_ready && self.language.raw.external_scanner_scan)
	{
		self.restore_scanner_state_from_stack(tree);
		self.lexer.reset(start_byte);
		self.lexer.start();
		bool* valid_tokens = self.language.external_tokens(external_lex_state);
		if (self.language.raw.external_scanner_scan(self.scanner_payload, &self.lexer.data, valid_tokens))
		{
			// The scanner gives the number of the external token, the
			// grammar knows the symbol that belongs to it.
			self.lexer.data.result_symbol = self.language.external_token_symbol(self.lexer.data.result_symbol);
			self.lexer.finish();
			sz leaf = self.make_leaf(tree);
			self.save_scanner_state(tree, leaf);
			return leaf;
		}
		self.lexer.reset(start_byte);
		self.lexer.start();
	}

	if (self.language.raw.lex_fn(&self.lexer.data, lex_state))
	{
		self.lexer.finish();
		return self.make_keyword_leaf(tree, state);
	}

	// The token could not be scanned, try again with the lexer mode of
	// the error state.
	self.lexer.reset(start_byte);
	self.lexer.start();
	if (self.language.raw.lex_fn(&self.lexer.data, self.language.lex_state(ERROR_STATE)))
	{
		self.lexer.finish();
		return self.make_keyword_leaf(tree, state);
	}

	// Nothing can be scanned here, skip the characters that cannot be
	// understood and report them as an error token.
	uint error_start = self.lexer.token_start_byte;
	uint error_end = error_start;
	Point error_start_point = self.lexer.token_start_point;
	Point error_end_point = error_start_point;
	while (true)
	{
		if (self.lexer.current_byte == error_end)
		{
			if (self.lexer.current_byte >= self.lexer.length) break;
			self.lexer.data.advance(&self.lexer.data, false);
		}
		error_end = self.lexer.current_byte;
		error_end_point = self.lexer.current_point;
		self.lexer.start();
		if (self.language.raw.lex_fn(&self.lexer.data, self.language.lex_state(ERROR_STATE)))
		{
			// The text that follows can be scanned again, the error only
			// covers the characters that were skipped.
			self.lexer.reset(error_end);
			break;
		}
	}
	return tree.add_leaf(ts_abi::TS_BUILTIN_SYM_ERROR, error_start, error_end, error_start_point, error_end_point);
}

<*
 Look for a token that the current state can shift and that makes the
 lookahead reducible. The token is inserted into the tree as a node
 without any text.
*>
fn bool Parser.try_missing_token(&self, ts_tree::Tree* tree, sz lookahead)
{
	ushort state = self.top_state();
	ushort symbol = tree.nodes.get_ref(lookahead).symbol;
	ushort token_count = (ushort)self.language.token_count();
	for (ushort candidate = 1; candidate < token_count; candidate++)
	{
		ushort next_state = self.language.shift_state(state, candidate);
		if (!next_state) continue;
		if (!self.language.has_reduce_action(next_state, symbol)) continue;

		// The token has no text, it sits at the end of the text that is
		// parsed so far.
		uint byte = self.stack_position(tree);
		Point point = ts_tree::tree_point_at(tree, byte);
		sz missing = tree.add_missing_leaf(candidate, byte, point);
		self.push(missing, next_state);
		return true;
	}
	return false;
}

<*
 The reduce actions that a state allows. Every action is listed once,
 the table holds the same action under several lookaheads.
*>
fn void Parser.collect_reduce_actions(&self, ushort state)
{
	self.reduce_candidates.clear();
	ushort token_count = (ushort)self.language.token_count();
	for (ushort symbol = 0; symbol < token_count; symbol++)
	{
		ts_language::TableEntry entry = self.language.table_entry(state, symbol);
		for (uint i = 0; i < entry.action_count; i++)
		{
			ts_language::Action action = self.language.action(entry, i);
			if (action.type != ts_abi::TS_ACTION_REDUCE) continue;
			bool known = false;
			foreach (ts_language::Action seen : self.reduce_candidates.array_view())
			{
				if (seen.production_id == action.production_id && seen.child_count == action.child_count)
				{
					known = true;
					break;
				}
			}
			if (known) continue;
			self.reduce_candidates.push(action);
		}
	}
}

<*
 Remember the stack and the tree so that a failed attempt can be undone.
*>
fn void Parser.save_state(&self, ts_tree::Tree* tree)
{
	self.saved_stack.clear();
	foreach (StackEntry entry : self.stack.array_view())
	{
		self.saved_stack.push(entry);
	}
	self.saved_node_count = (sz)tree.nodes.len();
	self.saved_link_count = (sz)tree.links.len();
}

<*
 Undo the changes that a failed attempt made.
*>
fn void Parser.restore_state(&self, ts_tree::Tree* tree)
{
	self.stack.clear();
	foreach (StackEntry entry : self.saved_stack.array_view())
	{
		self.stack.push(entry);
	}
	while ((sz)tree.nodes.len() > self.saved_node_count)
	{
		tree.nodes.remove_at(tree.nodes.len() - 1);
	}
	while ((sz)tree.links.len() > self.saved_link_count)
	{
		tree.links.remove_at(tree.links.len() - 1);
	}
}

<*
 Insert a token that is missing in the input. The parser looks for a
 token that the current state can shift and after that shift the
 lookahead can be reduced. The token is added as a node without any
 text, the tree shows it as a missing node.

 Often the state has to reduce a node before a token can be shifted. The
 parser tries the reductions that the state allows and keeps the one that
 makes the parse continue, the other attempts are undone.

 This is the same idea as the C runtime: a token that the grammar wants
 to see but that is not in the text is inserted as an empty node.
*>
fn bool Parser.push_missing_token(&self, ts_tree::Tree* tree, sz lookahead)
{
	if (self.missing_count >= MAX_MISSING_TOKENS) return false;
	if (self.try_missing_token(tree, lookahead)) return true;

	self.collect_reduce_actions(self.top_state());
	foreach (ts_language::Action action : self.reduce_candidates.array_view())
	{
		self.save_state(tree);
		self.reduce(tree, action, false);
		if (self.try_missing_token(tree, lookahead)) return true;
		self.restore_state(tree);
	}
	return false;
}

<*
 Apply a reduce action, the children of the new node are taken from the
 stack.
*>
fn void Parser.reduce(&self, ts_tree::Tree* tree, ts_language::Action action, bool end_of_non_terminal_extra)
{
	sz count = (sz)action.child_count;
	// The count of a reduce action does not include the extra tokens, they
	// are taken off the stack as well but they do not end the search.
	sz popped = 0;
	sz non_extra = 0;
	sz index = (sz)self.stack.len();
	while (non_extra < count && index > 0)
	{
		index--;
		popped++;
		if (!tree.nodes.get_ref(self.stack[index].subtree).extra) non_extra++;
	}
	sz start = (sz)self.stack.len() - popped;

	// The trailing extra tokens are not part of the new node, they are
	// put back on the stack after it.
	sz trailing = 0;
	while (trailing < popped && tree.nodes.get_ref(self.stack[start + popped - 1 - trailing].subtree).extra) trailing++;

	sz child_count = popped - trailing;
	self.scratch.clear();
	for (sz i = 0; i < child_count; i++)
	{
		self.scratch.push(self.stack[start + i].subtree);
	}
	// The trailing extra tokens are copied first because the stack moves
	// while the node is pushed.
	self.extras.clear();
	for (sz i = 0; i < trailing; i++)
	{
		self.extras.push(self.stack[start + child_count + i].subtree);
	}
	self.truncate(start);

	ushort state = self.top_state();
	ushort next_state = self.language.next_state(state, action.symbol);
	sz parent = tree.add_node(action.symbol, action.production_id, self.scratch.array_view());

	// The rule of an extra that is a rule of its own stays in the state
	// it was parsed in, the node of the extra becomes an extra itself.
	if (end_of_non_terminal_extra && next_state == state)
	{
		tree.nodes.get_ref(parent).extra = true;
	}
	self.push(parent, next_state);
	foreach (sz extra : self.extras.array_view())
	{
		self.push(extra, next_state);
	}
}

<*
 Try to recover from an error. When a state on the stack accepts the
 token the subtrees above that state are wrapped in an error node and the
 token is tried again. When no state accepts the token it is skipped.
*>
fn bool Parser.recover(&self, ts_tree::Tree* tree, sz lookahead)
{
	ushort symbol = tree.nodes.get_ref(lookahead).symbol;
	for (sz depth = (sz)self.stack.len(); depth > 0; depth--)
	{
		ushort state = self.stack[depth - 1].state;
		if (state == ERROR_STATE) continue;
		ts_language::TableEntry entry = self.language.table_entry(state, symbol);
		if (!entry.action_count) continue;
		ts_language::Action action = self.language.action(entry, 0);
		if (action.type == ts_abi::TS_ACTION_RECOVER) continue;

		self.scratch.clear();
		for (sz i = depth; i < (sz)self.stack.len(); i++)
		{
			self.scratch.push(self.stack[i].subtree);
		}
		self.truncate(depth);
		sz error = tree.add_node(ts_abi::TS_BUILTIN_SYM_ERROR, 0, self.scratch.array_view());
		self.push(error, state);
		return true;
	}
	return false;
}

<*
 Put everything that was parsed into an error node. The input ended before
 the document was complete.
*>
fn void Parser.wrap_in_error(&self, ts_tree::Tree* tree)
{
	self.scratch.clear();
	for (sz i = 0; i < (sz)self.stack.len(); i++)
	{
		sz subtree = self.stack[i].subtree;
		if (subtree != ts_subtree::NO_NODE) self.scratch.push(subtree);
	}
	self.stack.clear();
	self.push(ts_subtree::NO_NODE, INITIAL_STATE);
	sz error = tree.add_node(ts_abi::TS_BUILTIN_SYM_ERROR, 0, self.scratch.array_view());
	self.push(error, INITIAL_STATE);
}

<*
 Finish the parse and build the root node.
*>
fn bool Parser.accept(&self, ts_tree::Tree* tree)
{
	self.scratch.clear();
	for (sz i = 0; i < (sz)self.stack.len(); i++)
	{
		sz subtree = self.stack[i].subtree;
		if (subtree != ts_subtree::NO_NODE) self.scratch.push(subtree);
	}
	sz count = (sz)self.scratch.len();
	if (!count) return false;

	// The root is the last tree that is not an extra token.
	sz last = count;
	while (last > 0)
	{
		last--;
		if (!tree.nodes.get_ref(self.scratch[last]).extra) break;
	}

	sz root_tree = self.scratch[last];
	ushort root_symbol = tree.nodes.get_ref(root_tree).symbol;
	ushort root_production = tree.nodes.get_ref(root_tree).production_id;
	sz root_first_child = tree.nodes.get_ref(root_tree).first_child;
	sz root_child_count = tree.nodes.get_ref(root_tree).child_count;

	// The children of the new root are the trees below the root tree, the
	// children of the root tree and the trees above it.
	self.children.clear();
	for (sz i = 0; i < last; i++)
	{
		self.children.push(self.scratch[i]);
	}
	for (sz i = 0; i < root_child_count; i++)
	{
		self.children.push(tree.links[root_first_child + i]);
	}
	for (sz i = last + 1; i < count; i++)
	{
		self.children.push(self.scratch[i]);
	}

	// The tokens that could not be used end up in an error node.
	if (self.pending_errors.len())
	{
		self.extras.clear();
		foreach (sz error : self.pending_errors.array_view())
		{
			self.extras.push(error);
		}
		self.pending_errors.clear();
		sz error_node = tree.add_node(ts_abi::TS_BUILTIN_SYM_ERROR, 0, self.extras.array_view());
		self.children.push(error_node);
	}

	tree.root = tree.add_node(root_symbol, root_production, self.children.array_view());
	return true;
}

<*
 Throw away the state of the last parse, the parser can be used again
 after this.
*>
fn void Parser.reset(&self)
{
	self.reset_run();
	self.reusable.clear();
}

<*
 Throw away the state of the parse. The tokens of an old tree stay, they
 are used by the parse that follows.
*>
fn void Parser.reset_run(&self)
{
	self.stack.clear();
	self.pending_errors.clear();
	self.scratch.clear();
	self.extras.clear();
	self.children.clear();
	self.saved_stack.clear();
	self.reduce_candidates.clear();
	self.candidates.clear();
	self.skip_position = 0;
	self.missing_count = 0;
}

<*
 Use another grammar for the next parse.
*>
fn void Parser.set_language(&self, ts_language::Language language)
{
	self.language = language;
}

<*
 Parse a piece of source text and return the syntax tree. The tree is
 empty when the text could not be parsed at all.
*>
fn ts_tree::Tree? Parser.parse(&self, char[] source)
{
	self.reset();
	self.lexer.init(source);
	return self.parse_with_conflicts(source);
}

<*
 Parse a text again and use the tokens of the old tree that the change
 did not touch. The old tree has to be told about the change with
 Tree.edit before it is used.
*>
fn ts_tree::Tree? Parser.parse_with_old_tree(&self, ts_tree::Tree* old_tree, char[] source)
{
	self.reset();
	self.lexer.init(source);
	self.collect_reusable_tokens(old_tree);
	return self.parse_with_conflicts(source);
}

<*
 Parse a text that comes from a callback. The runtime reads utf8 only,
 the other encodings are refused.
*>
fn ts_tree::Tree? Parser.parse_input(&self, ts_lexer::Input* input)
{
	self.reset();
	if (!input || !input.read) return NOT_FOUND~;
	if (input.encoding != ts_lexer::INPUT_ENCODING_UTF8) return NOT_FOUND~;
	self.lexer.init_input(input);
	return self.parse_with_conflicts((char[]){});
}

<*
 The parse itself. The text is either given or read from a callback.
*>
fn ts_tree::Tree? Parser.run(&self, char[] source)
{
	self.reset_run();
	self.operation_count = 0;
	self.timed_out = false;
	self.limit_reached = false;
	self.start_clock = clock::now();
	self.create_scanner();
	defer self.destroy_scanner();
	ts_tree::Tree tree = ts_tree::tree_create(self.language, source);

	self.push(ts_subtree::NO_NODE, INITIAL_STATE);

	sz lookahead = ts_subtree::NO_NODE;
	bool needs_lex = true;
	bool recovered = false;

	while (true)
	{
		// The parse may be stopped when it takes too long or when it
		// does too much work, both are set by the caller.
		self.operation_count++;
		if (self.operation_limit && self.operation_count > self.operation_limit)
		{
			self.limit_reached = true;
			tree.release();
			return NOT_FOUND~;
		}
		if (self.timeout_micros && (self.operation_count % TIMEOUT_CHECK_INTERVAL) == 0)
		{
			long micros = (long)self.start_clock.to_now() / 1000;
			if (micros > 0 && (uint)micros > self.timeout_micros)
			{
				self.timed_out = true;
				tree.release();
				return NOT_FOUND~;
			}
		}
		ushort state = self.top_state();
		if (needs_lex)
		{
			needs_lex = false;
			recovered = false;
			self.missing_count = 0;
			lookahead = self.lex(&tree, state);
			if (lookahead == ts_subtree::NO_NODE)
			{
				// The parser stands at the end of a non terminal extra,
				// the rule of the extra is reduced without a token.
				if (!self.reduce_extra(&tree, state)) break;
				needs_lex = true;
				continue;
			}
		}
		ushort symbol = tree.nodes.get_ref(lookahead).symbol;
		ts_language::TableEntry entry = self.language.table_entry(state, symbol);

		int status = 0;

		// The actions of the entry are the ways that the parser can go
		// on. An action that only repeats does not move the parser
		// forward and is left out.
		self.collect_candidates(entry);

		// A keyword that the state does not know is no error when the
		// state knows the word of the grammar, the word is used then.
		if (!self.candidates.len())
		{
			ushort word = self.language.raw.keyword_capture_token;
			if (word && symbol != word && tree.nodes.get_ref(lookahead).is_keyword
				&& !self.language.is_reserved_word(state, symbol)
				&& self.language.has_actions(state, word))
			{
				ts_subtree::Subtree* node = tree.nodes.get_ref(lookahead);
				node.symbol = word;
				ts_abi::SymbolMetadata metadata = self.language.symbol_metadata(word);
				node.visible = metadata.visible;
				node.named = metadata.named;
				symbol = word;
				entry = self.language.table_entry(state, symbol);
				self.collect_candidates(entry);
			}
		}

		uint action_index = 0;
		if (self.candidates.len() > 1)
		{
			// The grammar gives more than one way to go on. The parser
			// takes the way that the branch of the current run names.
			sz conflict = self.conflict_index;
			if (state != self.last_conflict_state || symbol != self.last_conflict_symbol)
			{
				self.conflict_index++;
				self.last_conflict_state = state;
				self.last_conflict_symbol = symbol;
			}
			if (conflict >= (sz)self.conflict_choices.len())
			{
				// The branch has no choice for this conflict, the caller
				// has to make one.
				self.unresolved = true;
				self.unresolved_conflict = conflict;
				self.unresolved_count = (sz)self.candidates.len();
				tree.release();
				return NOT_FOUND~;
			}
			action_index = (uint)self.conflict_choices[conflict];
			if (action_index >= (uint)self.candidates.len()) action_index = 0;
		}

		if (self.candidates.len())
		{
			ts_language::Action action = *self.candidates.get_ref(action_index);
			if (action.type == ts_abi::TS_ACTION_SHIFT)
			{
				ushort next_state = action.extra ? state : action.state;
				if (action.extra) tree.nodes.get_ref(lookahead).extra = true;
				self.push(lookahead, next_state);
				self.skip_position = 0;
				needs_lex = true;
				status = 1;
			}
			else if (action.type == ts_abi::TS_ACTION_REDUCE)
			{
				self.reduce(&tree, action, false);
				status = 2;
			}
			else if (action.type == ts_abi::TS_ACTION_ACCEPT)
			{
				status = 3;
			}
			else if (action.type == ts_abi::TS_ACTION_RECOVER)
			{
				status = 4;
			}
		}

		if (status == 3)
		{
			if (!self.accept(&tree))
			{
				tree.release();
				return NOT_FOUND~;
			}
			break;
		}
		if (status == 2) continue;
		if (status == 1) continue;

		// The token is not valid in this state. The parser first looks for a
		// token that is missing in the input, a token that the state can
		// shift makes the parse continue. When that does not work the
		// parser tries to find a state on the stack that accepts the
		// token, when that does not work the token is skipped.
		if (self.push_missing_token(&tree, lookahead))
		{
			self.missing_count++;
			continue;
		}
		if (symbol == ts_abi::TS_BUILTIN_SYM_END)
		{
			// The input ended before the document was complete.
			self.wrap_in_error(&tree);
			if (!self.accept(&tree))
			{
				tree.release();
				return NOT_FOUND~;
			}
			break;
		}
		if (!recovered && self.recover(&tree, lookahead))
		{
			recovered = true;
			continue;
		}
		self.push_pending_error(lookahead);
		// The token is not part of the tree, the parser continues behind it.
		self.skip_position = tree.nodes.get_ref(lookahead).end_byte;
		needs_lex = true;
	}
	if (self.lexer.input) tree.set_owned_source(self.lexer.text());
	return tree;
}
