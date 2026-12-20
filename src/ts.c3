<*
 Module ts:

 The public API of the runtime. It ties the parser, the tree, the node
 API and the cursor together and offers the json grammar that ships with
 the project.

 Every object of the runtime is a value. A parser, a tree and a cursor
 own their memory, they are prepared with an init function and they are
 released with a release function. A query that has no answer returns an
 empty optional, it never returns a null handle.
*>
module ts;
import std::collections::list;
import std::core::dstring;
import std::core::string;
import ts_abi;
import ts_changed_ranges;
import ts_cursor;
import ts_language;
import ts_lexer;
import ts_node;
import ts_parser;
import ts_query;
import ts_query_cursor;
import ts_subtree;
import ts_tree;

alias Language = ts_language::Language;
alias Parser = ts_parser::Parser;
alias Tree = ts_tree::Tree;
alias Node = ts_node::Node;
alias Cursor = ts_cursor::Cursor;
alias Point = ts_lexer::Point;
alias DString = std::core::dstring::DString;
alias LanguageMetadata = ts_abi::LanguageMetadata;
alias Input = ts_lexer::Input;
alias InputEdit = ts_tree::InputEdit;
alias InputReadFn = ts_lexer::InputReadFn;
alias Range = ts_changed_ranges::Range;

<*
 The encodings that an input can use. The runtime reads utf8 only.
*>
const uint INPUT_ENCODING_UTF8 = ts_lexer::INPUT_ENCODING_UTF8;
const uint INPUT_ENCODING_UTF16LE = ts_lexer::INPUT_ENCODING_UTF16LE;
const uint INPUT_ENCODING_UTF16BE = ts_lexer::INPUT_ENCODING_UTF16BE;

<*
 The json grammar that is shipped with the project.
*>
fn Language json_language()
{
	return ts_language::language_from_raw(ts_abi::tree_sitter_json());
}

<*
 The c3 grammar that is shipped with the project. It is the grammar of the
 c3 language itself, it was generated with tree-sitter from the grammar
 of github.com/c3lang/tree-sitter-c3 and it uses an external scanner.
*>
fn Language c3_language()
{
	return ts_language::language_from_raw(ts_abi::tree_sitter_c3());
}

<*
 Use a grammar that tree-sitter generated. The tables of the grammar stay
 with the grammar, the runtime never copies them. This is the way to
 work with more than one grammar.

 @require raw != null : "The grammar must be given"
*>
fn Language language_from_raw(ts_abi::TsLanguage* raw) => ts_language::language_from_raw(raw);

<*
 The abi version of a grammar. The runtime only speaks ABI 15, so a
 grammar that reports another version cannot be used.

 @require language.raw != null : "The grammar must be set"
*>
fn uint language_abi_version(Language language) => language.abi_version();

<*
 The name of a grammar. The text is owned by the grammar and must not be
 released.

 @require language.raw != null : "The grammar must be set"
*>
fn String? language_name(Language language) => language.language_name();

<*
 The semantic version of a grammar. ABI 15 is the first version that
 carries it.

 @require language.raw != null : "The grammar must be set"
*>
fn LanguageMetadata language_metadata(Language language) => language.metadata();

<*
 The supertypes of a grammar, the slice is owned by the grammar.

 @require language.raw != null : "The grammar must be set"
*>
fn ushort[] language_supertypes(Language language) => language.supertypes();

<*
 The subtypes of a supertype, the slice is owned by the grammar. The
 slice is empty when the symbol is not a supertype.

 @require language.raw != null : "The grammar must be set"
*>
fn ushort[] language_subtypes(Language language, ushort supertype) => language.subtypes(supertype);

<*
 True when the symbol is a reserved word in the given parse state.

 @require language.raw != null : "The grammar must be set"
*>
fn bool language_is_reserved_word(Language language, ushort state, ushort symbol) => language.is_reserved_word(state, symbol);

<*
 The number of symbols of a grammar.

 @require language.raw != null : "The grammar must be set"
 @ensure return > 0 : "A grammar always has symbols"
*>
fn uint language_symbol_count(Language language) => language.symbol_count();

<*
 The number of tokens of a grammar.

 @require language.raw != null : "The grammar must be set"
*>
fn uint language_token_count(Language language) => language.token_count();

<*
 The number of aliases of a grammar.
 *
 @require language.raw != null : "The grammar must be set"
*>
fn uint language_alias_count(Language language) => language.alias_count();

<*
 The number of large parse states of a grammar, the small states share
 their table.
 *
 @require language.raw != null : "The grammar must be set"
*>
fn uint language_large_state_count(Language language) => language.large_state_count();

<*
 The number of productions of a grammar.
 *
 @require language.raw != null : "The grammar must be set"
*>
fn uint language_production_id_count(Language language) => language.production_id_count();

<*
 The number of parse states of a grammar.

 @require language.raw != null : "The grammar must be set"
*>
fn uint language_state_count(Language language) => language.state_count();

<*
 The number of fields of a grammar.

 @require language.raw != null : "The grammar must be set"
*>
fn uint language_field_count(Language language) => language.field_count();

<*
 The name of a symbol of a grammar. The text is owned by the grammar and
 must not be released.

 @require language.raw != null : "The grammar must be set"
*>
fn String? language_symbol_name(Language language, ushort symbol) => language.symbol_name(symbol);

<*
 The symbol of a grammar that has the given name, empty when there is no
 such symbol.

 @require language.raw != null : "The grammar must be set"
*>
fn ushort? language_symbol_for_name(Language language, String name, bool is_named) => language.symbol_for_name(name, is_named);

<*
 The number of the field with the given name, empty when there is no such
 field.

 @require language.raw != null : "The grammar must be set"
*>
fn ushort? language_field_id_for_name(Language language, String name) => language.field_id_for_name(name);

<*
 The kind of a symbol: regular, anonymous, supertype or auxiliary.

 @require language.raw != null : "The grammar must be set"
*>
fn uint language_symbol_type(Language language, ushort symbol) => language.symbol_type(symbol);

<*
 Prepare a parser that uses the given grammar.

 @require parser != null : "The parser must be given"
 @require language.raw != null : "The grammar must be set"
*>
fn void parser_init(Parser* parser, Language language)
{
	parser.init(language);
}

<*
 Release a parser and everything it still holds.

 @require parser != null : "The parser must be given"
*>
fn void parser_release(Parser* parser)
{
	parser.release();
}

<*
 Throw away the state of the last parse.

 @require parser != null : "The parser must be given"
*>
fn void parser_reset(Parser* parser)
{
	parser.reset();
}

<*
 Use another grammar for the next parse.

 @require parser != null : "The parser must be given"
 @require language.raw != null : "The grammar must be set"
*>
fn void parser_set_language(Parser* parser, Language language)
{
	parser.set_language(language);
}

<*
 Set the time that a parse may take. The parse gives up when the time is
 up, it returns nothing and parser_did_time_out tells that it happened.
 A time of zero means that the parse may take as long as it wants.

 @require parser != null : "The parser must be given"
*>
fn void parser_set_timeout_micros(Parser* parser, uint timeout_micros)
{
	parser.timeout_micros = timeout_micros;
}

<*
 Set the number of operations that a parse may do. The parse gives up when
 it has done that many, it returns nothing and
 parser_did_hit_operation_limit tells that it happened. A limit of zero
 means that the parse may do as much work as it wants.

 @require parser != null : "The parser must be given"
*>
fn void parser_set_operation_limit(Parser* parser, uint limit)
{
	parser.operation_limit = limit;
}

<*
 True when the last parse gave up because the time was up.

 @require parser != null : "The parser must be given"
*>
fn bool parser_did_time_out(Parser* parser) => parser.timed_out;

<*
 True when the last parse gave up because it did too much work.

 @require parser != null : "The parser must be given"
*>
fn bool parser_did_hit_operation_limit(Parser* parser) => parser.limit_reached;

<*
 Parse a piece of text and return the syntax tree. The tree is empty
 when the text could not be parsed at all.

 @require parser != null : "The parser must be given"
*>
fn Tree? parser_parse_string(Parser* parser, char[] source)
{
	return parser.parse(source);
}

<*
 Parse a text that comes from a callback and return the syntax tree. The
 runtime reads utf8 only, the other encodings are refused.

 @require parser != null : "The parser must be given"
 @require input != null : "The input must be given"
*>
fn Tree? parser_parse_input(Parser* parser, Input* input)
{
	return parser.parse_input(input);
}

<*
 Tell a tree that the text changed. The tree moves the ranges of the
 nodes that the change touches and marks them as changed. The text is the
 new text of the tree, the caller owns it.

 @require tree != null : "The tree must be given"
*>
fn void tree_edit(Tree* tree, InputEdit edit, char[] source)
{
	tree.edit(edit, source);
}

<*
 Parse a text again and use the tokens of the old tree that the change
 did not touch. The old tree has to be told about the change with
 tree_edit before it is used.

 @require parser != null : "The parser must be given"
*>
fn Tree? parser_parse_with_old_tree(Parser* parser, Tree* old_tree, char[] source)
{
	return parser.parse_with_old_tree(old_tree, source);
}

<*
 Release a tree and everything below it.

 @require tree != null : "The tree must be given"
*>
fn void tree_release(Tree* tree)
{
	tree.release();
}

<*
 The root node of a tree.

 @require tree != null : "The tree must be given"
 @ensure return.tree == tree : "The root node belongs to the tree"
*>
fn Node tree_root_node(Tree* tree) => ts_node::tree_root_node(tree);

<*
 True when the tree holds an error.

 @require tree != null : "The tree must be given"
*>
fn bool tree_has_error(Tree* tree)
{
	if (tree.root == ts_subtree::NO_NODE) return false;
	return tree.nodes.get_ref(tree.root).has_error;
}

<*
 The ranges of the text that the two trees do not agree on. The old tree
 has to be told about the change with tree_edit before it is used, the
 ranges are in the coordinates of the new text.

 The caller owns the list that comes back and releases it with free.

 @require old_tree != null : "The old tree must be given"
 @require new_tree != null : "The new tree must be given"
*>
fn List{Range} tree_get_changed_ranges(Tree* old_tree, Tree* new_tree)
{
	return ts_changed_ranges::changed_ranges(old_tree, new_tree);
}

<*
 The name of the type of a node. The text is owned by the grammar.
*>
fn String? node_type(Node node) => node.type();

<*
 The first byte of a node.
*>
fn uint node_start_byte(Node node) => node.start_byte();

<*
 The byte after a node.
*>
fn uint node_end_byte(Node node) => node.end_byte();

<*
 The position of the start of a node.
*>
fn Point node_start_point(Node node) => node.start_point();

<*
 The position of the end of a node.
*>
fn Point node_end_point(Node node) => node.end_point();

<*
 The number of children of a node.

 @require node.tree != null : "The node must belong to a tree"
*>
fn sz node_child_count(Node node) => node.child_count();

<*
 The child at the given index, empty when there is no such child.

 @require node.tree != null : "The node must belong to a tree"
 @require index >= 0 : "The index may not be negative"
*>
fn Node? node_child(Node node, sz index) => node.child(index);

<*
 The number of named children of a node.
*>
fn sz node_named_child_count(Node node) => node.named_child_count();

<*
 The named child at the given index, empty when there is no such child.

 @require node.tree != null : "The node must belong to a tree"
 @require index >= 0 : "The index may not be negative"
*>
fn Node? node_named_child(Node node, sz index) => node.named_child(index);

<*
 The parent of a node, empty when the node is the root.

 @require node.tree != null : "The node must belong to a tree"
*>
fn Node? node_parent(Node node) => node.parent();

<*
 The next sibling of a node, empty when there is none.

 @require node.tree != null : "The node must belong to a tree"
*>
fn Node? node_next_sibling(Node node) => node.next_sibling();

<*
 The previous sibling of a node, empty when there is none.

 @require node.tree != null : "The node must belong to a tree"
*>
fn Node? node_prev_sibling(Node node) => node.prev_sibling();

<*
 The field name of a child of a node, empty when the child has no field.

 @require node.tree != null : "The node must belong to a tree"
 @require index >= 0 : "The index may not be negative"
*>
fn String? node_field_name_for_child(Node node, sz index) => node.field_name_for_child(index);

<*
 The s expression of a node, the caller owns the returned string.
*>
fn DString node_sexp(Node node) => node.sexp();

<*
 The s expression of a node with every node in it, the anonymous tokens
 are part of the text as well. The caller owns the returned string.
*>
fn DString node_sexp_all(Node node) => node.sexp_all();

<*
 True when the node or one of its children holds an error.
*>
fn bool node_has_error(Node node) => node.has_error();

<*
 True when the node has a name of its own, an anonymous token does not.
*>
fn bool node_is_named(Node node) => node.is_named();

<*
 True when the node stands for a token that is missing in the input.
*>
fn bool node_is_missing(Node node) => node.is_missing();

<*
 True when the node stands for a part of the text that could not be
 understood.
*>
fn bool node_is_error(Node node) => node.is_error();

<*
 True when the node is an extra, a comment for example. An extra node does
 not take a place in the structure of the tree.
*>
fn bool node_is_extra(Node node) => node.is_extra();

<*
 The number of visible nodes below the node.
*>
fn sz node_descendant_count(Node node) => node.descendant_count();

<*
 The number of named nodes below the node.
*>
fn sz node_named_descendant_count(Node node) => node.named_descendant_count();

<*
 The smallest node that spans the given byte range.

 @require node.tree != null : "The node must belong to a tree"
 @require start_byte <= end_byte : "The range must not run backwards"
*>
fn Node? node_descendant_for_byte_range(Node node, uint start_byte, uint end_byte) => node.descendant_for_byte_range(start_byte, end_byte);

<*
 The smallest named node that spans the given byte range.

 @require node.tree != null : "The node must belong to a tree"
 @require start_byte <= end_byte : "The range must not run backwards"
*>
fn Node? node_named_descendant_for_byte_range(Node node, uint start_byte, uint end_byte) => node.named_descendant_for_byte_range(start_byte, end_byte);

<*
 The smallest node that spans the given point range.
*>
fn Node? node_descendant_for_point_range(Node node, Point start_point, Point end_point)
{
	return node.descendant_for_point_range(start_point, end_point);
}

<*
 The smallest named node that spans the given point range.
*>
fn Node? node_named_descendant_for_point_range(Node node, Point start_point, Point end_point)
{
	return node.named_descendant_for_point_range(start_point, end_point);
}

<*
 The first child of a node that stands at or behind the given byte, the
 anonymous children are part of the answer.
*>
fn Node? node_first_child_for_byte(Node node, uint byte)
{
	return node.child_for_byte(byte, true);
}

<*
 The first named child of a node that stands at or behind the given byte.
*>
fn Node? node_first_named_child_for_byte(Node node, uint byte)
{
	return node.child_for_byte(byte, false);
}

<*
 The symbol of a node without the alias of its production.
*>
fn ushort node_grammar_symbol(Node node) => node.grammar_symbol();

<*
 The name of the symbol of a node without the alias of its production.
*>
fn String? node_grammar_type(Node node) => node.grammar_type();

<*
 True when both handles point at the same node of the same tree.
*>
fn bool node_eq(Node node, Node other) => node.eq(other);

<*
 Prepare a cursor at the root of a tree.

 @require cursor != null : "The cursor must be given"
 @require tree != null : "The tree must be given"
*>
fn void cursor_init(Cursor* cursor, Tree* tree)
{
	cursor.init(tree);
}

<*
 Release a cursor.

 @require cursor != null : "The cursor must be given"
*>
fn void cursor_release(Cursor* cursor)
{
	cursor.release();
}

<*
 Move a cursor to the first child of the current node.

 @require cursor != null : "The cursor must be given"
*>
fn bool cursor_goto_first_child(Cursor* cursor) => cursor.goto_first_child();

<*
 Move a cursor to the next sibling of the current node.

 @require cursor != null : "The cursor must be given"
*>
fn bool cursor_goto_next_sibling(Cursor* cursor) => cursor.goto_next_sibling();

<*
 Move a cursor to the parent of the current node.

 @require cursor != null : "The cursor must be given"
*>
fn bool cursor_goto_parent(Cursor* cursor) => cursor.goto_parent();

<*
 Move a cursor to the first child that reaches beyond the given byte.

 @require cursor != null : "The cursor must be given"
*>
fn bool cursor_goto_first_child_for_byte(Cursor* cursor, uint byte) => cursor.goto_first_child_for_byte(byte);

<*
 The node that a cursor points at.

 @require cursor != null : "The cursor must be given"
*>
fn Node cursor_current_node(Cursor* cursor) => cursor.current_node();

<*
 The name of the field that the node of a cursor sits in.

 @require cursor != null : "The cursor must be given"
*>
fn String? cursor_current_field_name(Cursor* cursor) => cursor.current_field_name();

<*
 The query engine. A query is a pattern that is matched against a tree,
 the cursor walks the tree and gives the matches.
*>
alias Query = ts_query::Query;
alias QueryCursor = ts_query_cursor::QueryCursor;
alias QueryMatch = ts_query_cursor::QueryMatch;
alias QueryCapture = ts_query_cursor::QueryCapture;
alias QueryPredicate = ts_query::QueryPredicate;

<*
 Make a query out of a pattern. The pattern is the text of a tree-sitter
 query. The function gives back an empty query when the pattern has an
 error, the place of the error is in error_offset and the kind of the
 error is in error_type.

 @require language.raw != null : "The grammar must be set"
 @require error_offset != null : "The offset of the error must be given"
 @require error_type != null : "The kind of the error must be given"
*>
fn Query? query_new(Language language, String source, uint* error_offset, uint* error_type)
{
	return ts_query::query_new(language, source, error_offset, error_type);
}

<*
 Release a query and everything it holds.

 @require query != null : "The query must be given"
*>
fn void query_release(Query* query)
{
	query.release();
}

<*
 The number of patterns of a query.

 @require query != null : "The query must be given"
*>
fn uint query_pattern_count(Query* query) => query.pattern_count();

<*
 The number of captures of a query.

 @require query != null : "The query must be given"
*>
fn uint query_capture_count(Query* query) => query.capture_count();

<*
 The name of a capture of a query, the text belongs to the query.

 @require query != null : "The query must be given"
*>
fn String? query_capture_name_for_id(Query* query, uint index) => query.capture_name_for_id(index);

<*
 The text of a string that a query holds.

 @require query != null : "The query must be given"
*>
fn String? query_string_value_for_id(Query* query, uint index) => query.string_value_for_id(index);

<*
 The predicates of a pattern, the caller owns the returned list.

 @require query != null : "The query must be given"
*>
fn QueryPredicate[] query_predicates_for_pattern(Query* query, uint pattern_index) => query.predicates_for_pattern(pattern_index);

<*
 Do not use a pattern of a query.

 @require query != null : "The query must be given"
*>
fn void query_disable_pattern(Query* query, uint pattern_index)
{
	query.disable_pattern(pattern_index);
}

<*
 Do not use the captures with the given name.

 @require query != null : "The query must be given"
*>
fn void query_disable_capture(Query* query, String name)
{
	query.disable_capture(name);
}

<*
 Use the captures with the given name again.

 @require query != null : "The query must be given"
*>
fn void query_enable_capture(Query* query, String name)
{
	query.enable_capture(name);
}

<*
 Make a cursor that walks a tree and gives the matches of a query.
*>
fn QueryCursor query_cursor_new() => ts_query_cursor::query_cursor_new();

<*
 Release a cursor.

 @require cursor != null : "The cursor must be given"
*>
fn void query_cursor_release(QueryCursor* cursor)
{
	cursor.release();
}

<*
 Match a query against a node and the nodes below it.

 @require cursor != null : "The cursor must be given"
 @require query != null : "The query must be given"
*>
fn void query_cursor_exec(QueryCursor* cursor, Query* query, Node node)
{
	cursor.exec(query, node);
}

<*
 The next match of the query, false when there is no match left.

 @require cursor != null : "The cursor must be given"
*>
fn bool query_cursor_next_match(QueryCursor* cursor, QueryMatch* match) => cursor.next_match(match);

<*
 The next capture of the query, false when there is no capture left.

 @require cursor != null : "The cursor must be given"
*>
fn bool query_cursor_next_capture(QueryCursor* cursor, QueryCapture* capture, uint* capture_index) => cursor.next_capture(capture, capture_index);

<*
 The number of matches that the cursor keeps at most.

 @require cursor != null : "The cursor must be given"
*>
fn void query_cursor_set_match_limit(QueryCursor* cursor, uint limit)
{
	cursor.set_match_limit(limit);
}

<*
 True when the cursor had to stop before it was done.

 @require cursor != null : "The cursor must be given"
*>
fn bool query_cursor_did_exceed_match_limit(QueryCursor* cursor) => cursor.did_exceed_match_limit();

<*
 Only match the part of the tree that lies between the two places.

 @require cursor != null : "The cursor must be given"
*>
fn void query_cursor_set_byte_range(QueryCursor* cursor, uint start_byte, uint end_byte)
{
	cursor.set_byte_range(start_byte, end_byte);
}

<*
 Only match the part of the tree that lies between the two places.

 @require cursor != null : "The cursor must be given"
*>
fn void query_cursor_set_point_range(QueryCursor* cursor, Point start, Point end)
{
	cursor.set_point_range(start, end);
}

