module test_query;
import std::core::string;
import std::core::test;
import ts;
import ts_query;
import ts_query_cursor;

<*
 Compare a name with a piece of text.
*>
fn bool is_text(String value, String expected)
{
	return value.compare_to(expected) == 0;
}

<*
 A parsed document together with the parser that made it.
*>
struct Doc
{
	ts::Parser parser;
	ts::Tree tree;
}

<*
 Parse a piece of json.
*>
fn Doc doc_parse(char[] source)
{
	Doc doc;
	doc.parser.init(ts::json_language());
	doc.tree = (ts::Tree){};
	if (try ts::Tree tree = doc.parser.parse(source))
	{
		doc.tree = tree;
	}
	return doc;
}

<*
 Throw the document away.
*>
fn void Doc.release(&self)
{
	self.tree.release();
	self.parser.release();
}

<*
 Parse a query, it is empty when the source does not hold a query.
*>
fn ts_query::Query? make_query(char[] source)
{
	uint error_offset = 0;
	uint error_type = 0;
	return ts_query::query_new(ts::json_language(), (String)source, &error_offset, &error_type);
}

<*
 The number of matches that a query finds in a document.
*>
fn uint matches_in(char[] source, char[] query_source)
{
	Doc doc = doc_parse(source);
	defer doc.release();
	if (try ts_query::Query query = make_query(query_source))
	{
		defer query.release();
		ts_query_cursor::QueryCursor cursor = ts_query_cursor::query_cursor_new();
		defer cursor.release();
		cursor.exec(&query, ts::tree_root_node(&doc.tree));
		ts_query_cursor::QueryMatch match;
		uint count = 0;
		while (cursor.next_match(&match)) count++;
		return count;
	}
	test::@check(false, "the query holds");
	return 0;
}

<*
 The number of captures that the matches of a query hold.
*>
fn uint captures_in(char[] source, char[] query_source)
{
	Doc doc = doc_parse(source);
	defer doc.release();
	if (try ts_query::Query query = make_query(query_source))
	{
		defer query.release();
		ts_query_cursor::QueryCursor cursor = ts_query_cursor::query_cursor_new();
		defer cursor.release();
		cursor.exec(&query, ts::tree_root_node(&doc.tree));
		ts_query_cursor::QueryMatch match;
		uint count = 0;
		while (cursor.next_match(&match)) count += match.capture_count;
		return count;
	}
	test::@check(false, "the query holds");
	return 0;
}


fn void test_query_matches_a_named_node() @test
{
	// The document holds one number.
	test::eq(1, (int)matches_in("{\"a\": 1}", "(number)"));
	// The document holds two numbers.
	test::eq(2, (int)matches_in("{\"a\": 1, \"b\": 2}", "(number)"));
	// The document holds no number at all.
	test::eq(0, (int)matches_in("{\"a\": \"b\"}", "(number)"));
}

fn void test_query_matches_an_anonymous_token() @test
{
	// The array holds one comma.
	test::eq(1, (int)matches_in("[1, 2]", "\",\""));
	// The object holds no comma.
	test::eq(0, (int)matches_in("{\"a\": 1}", "\",\""));
	// The object holds one opening brace.
	test::eq(1, (int)matches_in("{\"a\": 1}", "\"{\""));
	// The object holds one closing brace.
	test::eq(1, (int)matches_in("{\"a\": 1}", "\"}\""));
}

fn void test_query_matches_a_wildcard() @test
{
	// The document, the object, the two braces, the pair, the string,
	// the two quotes, the content, the colon and the number.
	test::eq(11, (int)matches_in("{\"a\": 1}", "_"));
	// The named nodes of the document.
	test::eq(6, (int)matches_in("{\"a\": 1}", "(_)"));
}

fn void test_query_matches_a_supertype() @test
{
	// The value of the pair is the string and the number, the object
	// is a value as well.
	test::eq(3, (int)matches_in("{\"a\": 1}", "(_value)"));
}

fn void test_query_matches_a_field() @test
{
	// The pair holds a key and a value.
	test::eq(1, (int)matches_in("{\"a\": 1}", "(pair key: (string) value: (number))"));
	// The value of the pair is a string, not a number.
	test::eq(0, (int)matches_in("{\"a\": \"b\"}", "(pair key: (string) value: (number))"));
	// The object holds no pair at all.
	test::eq(0, (int)matches_in("[]", "(pair key: (string) value: (number))"));
}

fn void test_query_matches_a_negated_field() @test
{
	// The pair holds a key, the pair does not match.
	test::eq(0, (int)matches_in("{\"a\": 1}", "(pair !key)"));
	// The key stands in the pair, the object has no key.
	test::eq(1, (int)matches_in("{\"a\": 1}", "(object !key)"));
}

fn void test_query_matches_an_alternation() @test
{
	// The document holds an object.
	test::eq(1, (int)matches_in("{\"a\": 1}", "[ (object) (array) ]"));
	// The document holds an array.
	test::eq(1, (int)matches_in("[1, 2]", "[ (object) (array) ]"));
	// The document holds a number.
	test::eq(0, (int)matches_in("1", "[ (object) (array) ]"));
	// The alternation of two texts, the array holds a comma and a
	// closing bracket.
	test::eq(2, (int)matches_in("[1, 2]", "[ \",\" \"]\"]"));
}

fn void test_query_matches_a_quantifier() @test
{
	// The array holds two numbers, the step takes one of them.
	test::eq(1, (int)matches_in("[1, 2]", "(array (number))"));
	// The empty array holds no number at all.
	test::eq(0, (int)matches_in("[]", "(array (number))"));
	// The quantifier takes every number of the array.
	test::eq(2, (int)captures_in("[1, 2]", "(array (number)+ @n)"));
	// The step without a quantifier takes one number of the array.
	test::eq(1, (int)captures_in("[1, 2]", "(array (number) @n)"));
	// The star may leave the numbers out.
	test::eq(1, (int)matches_in("[]", "(array (number)*)"));
	// The question mark may leave the number out.
	test::eq(1, (int)matches_in("[]", "(array (number)?)"));
	// The plus needs a number.
	test::eq(0, (int)matches_in("[]", "(array (number)+)"));
	// The quantifier of an alternation works as well.
	test::eq(2, (int)captures_in("[1, 2]", "(array [(number) (string)]* @n)"));
}

fn void test_query_backs_off_the_quantifier() @test
{
	// The first quantifier takes both numbers, the last step needs a
	// third one, the quantifier gives one number back.
	test::eq(2, (int)captures_in("[1, 2]", "(array (number)+ @a (number) @b)"));
	test::eq(0, (int)captures_in("[1]", "(array (number)+ @a (number) @b)"));
}

fn void test_query_captures_a_node() @test
{
	Doc doc = doc_parse("{\"a\": 1}");
	defer doc.release();
	if (try ts_query::Query query = make_query("(pair value: (number) @value)"))
	{
		defer query.release();
		ts_query_cursor::QueryCursor cursor = ts_query_cursor::query_cursor_new();
		defer cursor.release();
		cursor.exec(&query, ts::tree_root_node(&doc.tree));

		ts_query_cursor::QueryMatch match;
		test::@check(cursor.next_match(&match), "the query finds a match");
		test::eq(1, (int)match.capture_count);
		test::eq(0, (int)match.captures[0].index);
		test::@check(is_text(ts::node_type(match.captures[0].node) ?? "", "number"), "the capture holds the number");
		test::eq(6, (int)ts::node_start_byte(match.captures[0].node));
		test::eq(7, (int)ts::node_end_byte(match.captures[0].node));
		test::@check(!cursor.next_match(&match), "the query finds no second match");
	}
	else
	{
		test::@check(false, "the query holds");
	}
}

fn void test_query_sorts_the_captures_of_a_match() @test
{
	Doc doc = doc_parse("{\"a\": 1}");
	defer doc.release();
	if (try ts_query::Query query = make_query("(pair key: (string) @key value: (number) @value)"))
	{
		defer query.release();
		ts_query_cursor::QueryCursor cursor = ts_query_cursor::query_cursor_new();
		defer cursor.release();
		cursor.exec(&query, ts::tree_root_node(&doc.tree));

		ts_query_cursor::QueryMatch match;
		test::@check(cursor.next_match(&match), "the query finds a match");
		test::eq(2, (int)match.capture_count);
		// The key stands before the value in the tree.
		test::eq(1, (int)ts::node_start_byte(match.captures[0].node));
		test::eq(6, (int)ts::node_start_byte(match.captures[1].node));
	}
	else
	{
		test::@check(false, "the query holds");
	}
}

fn void test_query_hands_out_the_captures_one_by_one() @test
{
	Doc doc = doc_parse("{\"a\": 1, \"b\": 2}");
	defer doc.release();
	if (try ts_query::Query query = make_query("(pair value: (number) @v)"))
	{
		defer query.release();
		ts_query_cursor::QueryCursor cursor = ts_query_cursor::query_cursor_new();
		defer cursor.release();
		cursor.exec(&query, ts::tree_root_node(&doc.tree));

		ts_query_cursor::QueryCapture capture;
		uint capture_index = 0;
		uint count = 0;
		uint first_start = 0;
		uint second_start = 0;
		while (cursor.next_capture(&capture, &capture_index))
		{
			test::@check(is_text(ts::node_type(capture.node) ?? "", "number"), "the capture holds a number");
			test::eq(0, (int)capture.index);
			if (count == 0) first_start = ts::node_start_byte(capture.node);
			if (count == 1) second_start = ts::node_start_byte(capture.node);
			count++;
		}
		test::eq(2, (int)count);
		test::eq(6, (int)first_start);
		test::eq(14, (int)second_start);
	}
	else
	{
		test::@check(false, "the query holds");
	}
}

fn void test_query_matches_a_nested_pattern() @test
{
	// The value of the pair is an object with a pair in it.
	test::eq(1, (int)matches_in("{\"a\": {\"b\": 1}}", "(object (pair value: (object (pair value: (number)))))"));
	// The object of the document holds a pair with a number in it.
	test::eq(1, (int)matches_in("{\"a\": {\"b\": 1}}", "(object (pair value: (number)))"));
	// The object of the document holds a pair with an object in it.
	test::eq(0, (int)matches_in("{\"a\": {\"b\": 1}}", "(object (pair value: (object (pair value: (string)))))"));
}

fn void test_query_runs_an_eq_predicate() @test
{
	// The value of the pair is the number 1.
	test::eq(1, (int)matches_in("{\"a\": 1}", "(pair value: (number) @v (#eq? @v \"1\"))"));
	// The value of the pair is the number 2.
	test::eq(0, (int)matches_in("{\"a\": 2}", "(pair value: (number) @v (#eq? @v \"1\"))"));
	// The negated predicate throws the match away the other way round.
	test::eq(1, (int)matches_in("{\"a\": 2}", "(pair value: (number) @v (#not-eq? @v \"1\"))"));
	test::eq(0, (int)matches_in("{\"a\": 1}", "(pair value: (number) @v (#not-eq? @v \"1\"))"));
}

fn void test_query_runs_an_any_of_predicate() @test
{
	test::eq(1, (int)matches_in("{\"a\": 1}", "(pair value: (number) @v (#any-of? @v \"1\" \"2\"))"));
	test::eq(0, (int)matches_in("{\"a\": 3}", "(pair value: (number) @v (#any-of? @v \"1\" \"2\"))"));
	test::eq(1, (int)matches_in("{\"a\": 3}", "(pair value: (number) @v (#not-any-of? @v \"1\" \"2\"))"));
	test::eq(0, (int)matches_in("{\"a\": 1}", "(pair value: (number) @v (#not-any-of? @v \"1\" \"2\"))"));
}

fn void test_query_runs_a_match_predicate() @test
{
	// The pattern of the predicate is a regular expression, it is run
	// against the text of the node.
	test::eq(1, (int)matches_in("{\"a\": 1}", "(pair value: (number) @v (#match? @v \"1\"))"));
	test::eq(0, (int)matches_in("{\"a\": 2}", "(pair value: (number) @v (#match? @v \"1\"))"));
	// The expression does not have to cover the whole text.
	test::eq(1, (int)matches_in("{\"a\": 12}", "(pair value: (number) @v (#match? @v \"2\"))"));
	// A set of characters.
	test::eq(1, (int)matches_in("{\"a\": 12}", "(pair value: (number) @v (#match? @v \"[0-9]+\"))"));
	test::eq(0, (int)matches_in("{\"a\": \"x\"}", "(pair value: (number) @v (#match? @v \"[0-9]+\"))"));
	// A shorthand for a set of characters, the query text holds a double
	// backslash so that the expression sees one.
	test::eq(1, (int)matches_in("{\"a\": 12}", "(pair value: (number) @v (#match? @v \"\\\\d+\"))"));
	test::eq(0, (int)matches_in("{\"a\": \"x\"}", "(pair value: (number) @v (#match? @v \"\\\\d+\"))"));
	// The start and the end of the text.
	test::eq(1, (int)matches_in("{\"a\": 12}", "(pair value: (number) @v (#match? @v \"^12$\"))"));
	test::eq(0, (int)matches_in("{\"a\": 12}", "(pair value: (number) @v (#match? @v \"^2$\"))"));
}

fn void test_query_reports_a_broken_regular_expression() @test
{
	uint error_offset = 0;
	uint error_type = 0;
	if (try ts_query::Query query = ts_query::query_new(ts::json_language(), "(pair value: (number) @v (#match? @v \"[\"))", &error_offset, &error_type))
	{
		query.release();
		test::@check(false, "the query is refused");
	}
	else
	{
		test::@check(error_type == ts_query::QUERY_ERROR_REGEX, "the query reports the broken expression");
	}
}

fn void test_query_keeps_an_unknown_predicate() @test
{
	// A predicate that the cursor does not know never throws a match
	// away.
	test::eq(1, (int)matches_in("{\"a\": 1}", "(pair value: (number) @v (#set! @v))"));
}

fn void test_query_holds_the_predicates_of_a_pattern() @test
{
	if (try ts_query::Query query = make_query("(pair value: (number) @v (#eq? @v \"1\"))"))
	{
		defer query.release();
		test::eq(1, (int)query.pattern_count());
		ts_query::QueryPredicate[] predicates = query.predicates_for_pattern(0);
		test::eq(1, (int)predicates.len);
		test::@check(is_text(predicates[0].name, "eq?"), "the predicate has a name");
		test::eq(2, (int)predicates[0].args.len);
		test::@check(predicates[0].args[0].is_capture, "the first argument is a capture");
		test::@check(!predicates[0].args[1].is_capture, "the second argument is a text");
		test::@check(is_text(predicates[0].args[1].literal, "1"), "the second argument holds the text");
	}
	else
	{
		test::@check(false, "the query holds");
	}
}

fn void test_query_holds_the_names_of_the_captures() @test
{
	if (try ts_query::Query query = make_query("(pair key: (string) @key value: (number) @value)"))
	{
		defer query.release();
		test::eq(2, (int)query.capture_count());
		test::@check(is_text(query.capture_name_for_id(0) ?? "", "key"), "the first capture has a name");
		test::@check(is_text(query.capture_name_for_id(1) ?? "", "value"), "the second capture has a name");
		test::@check(!(query.capture_name_for_id(2) ?? "").len, "a capture that does not exist is empty");
	}
	else
	{
		test::@check(false, "the query holds");
	}
}

fn void test_query_holds_the_texts_of_the_query() @test
{
	if (try ts_query::Query query = make_query("(pair value: (number) @v (#eq? @v \"1\"))"))
	{
		defer query.release();
		test::@check(is_text(query.string_value_for_id(0) ?? "", "1"), "the text of the query is known");
	}
	else
	{
		test::@check(false, "the query holds");
	}
}

fn void test_query_skips_the_comments() @test
{
	// A comment runs up to the end of the line.
	test::eq(1, (int)matches_in("{\"a\": 1}", "; a comment\n(number)"));
	test::eq(1, (int)matches_in("{\"a\": 1}", "(number) ; a comment"));
}

fn void test_query_holds_to_an_anchor() @test
{
	// The content of the string is not the first child of the string.
	test::eq(1, (int)matches_in("{\"a\": 1}", "(string (string_content))"));
	test::eq(0, (int)matches_in("{\"a\": 1}", "(string . (string_content))"));
	// The brace is not the last child of the object, the pair comes
	// after it.
	test::eq(1, (int)matches_in("{\"a\": 1}", "(object \"{\")"));
	test::eq(0, (int)matches_in("{\"a\": 1}", "(object \"{\" .)"));
}

fn void test_query_holds_to_a_byte_range() @test
{
	Doc doc = doc_parse("{\"a\": 1, \"b\": 2}");
	defer doc.release();
	if (try ts_query::Query query = make_query("(number) @n"))
	{
		defer query.release();
		ts_query_cursor::QueryCursor cursor = ts_query_cursor::query_cursor_new();
		defer cursor.release();
		// Only the second number lies in the range.
		cursor.set_byte_range(14, 15);
		cursor.exec(&query, ts::tree_root_node(&doc.tree));

		ts_query_cursor::QueryMatch match;
		test::@check(cursor.next_match(&match), "the query finds a match");
		test::eq(14, (int)ts::node_start_byte(match.captures[0].node));
		test::@check(!cursor.next_match(&match), "the query finds no second match");
	}
	else
	{
		test::@check(false, "the query holds");
	}
}

fn void test_query_holds_to_a_point_range() @test
{
	Doc doc = doc_parse("{\n  \"a\": 1\n}");
	defer doc.release();
	if (try ts_query::Query query = make_query("(number) @n"))
	{
		defer query.release();
		ts_query_cursor::QueryCursor cursor = ts_query_cursor::query_cursor_new();
		defer cursor.release();
		// Only the number of the second line lies in the range.
		cursor.set_point_range((ts::Point){ .row = 1, .column = 0 }, (ts::Point){ .row = 1, .column = 20 });
		cursor.exec(&query, ts::tree_root_node(&doc.tree));

		ts_query_cursor::QueryMatch match;
		test::@check(cursor.next_match(&match), "the query finds a match");
		test::eq(1, (int)ts::node_start_point(match.captures[0].node).row);
		test::@check(!cursor.next_match(&match), "the query finds no second match");
	}
	else
	{
		test::@check(false, "the query holds");
	}
}

fn void test_query_reports_a_syntax_error() @test
{
	uint error_offset = 0;
	uint error_type = 0;
	if (try ts_query::Query query = ts_query::query_new(ts::json_language(), "(number", &error_offset, &error_type))
	{
		query.release();
		test::@check(false, "the query does not hold");
	}
	else
	{
		test::@check(error_type != 0, "the error has a kind");
		test::@check(error_offset > 0, "the error has a place");
	}
}

fn void test_query_reports_an_unknown_node_type() @test
{
	uint error_offset = 0;
	uint error_type = 0;
	if (try ts_query::Query query = ts_query::query_new(ts::json_language(), "(does_not_exist)", &error_offset, &error_type))
	{
		query.release();
		test::@check(false, "the query does not hold");
	}
	else
	{
		test::eq((int)ts_query::QUERY_ERROR_NODE_TYPE, (int)error_type);
		test::eq(1, (int)error_offset);
	}
}

fn void test_query_reports_an_unknown_field() @test
{
	uint error_offset = 0;
	uint error_type = 0;
	if (try ts_query::Query query = ts_query::query_new(ts::json_language(), "(pair nope: (number))", &error_offset, &error_type))
	{
		query.release();
		test::@check(false, "the query does not hold");
	}
	else
	{
		test::eq((int)ts_query::QUERY_ERROR_FIELD, (int)error_type);
	}
}

fn void test_query_disables_a_pattern() @test
{
	Doc doc = doc_parse("{\"a\": 1, \"b\": 2}");
	defer doc.release();
	if (try ts_query::Query query = make_query("(number)"))
	{
		defer query.release();
		ts_query_cursor::QueryCursor cursor = ts_query_cursor::query_cursor_new();
		defer cursor.release();

		cursor.exec(&query, ts::tree_root_node(&doc.tree));
		ts_query_cursor::QueryMatch match;
		uint count = 0;
		while (cursor.next_match(&match)) count++;
		test::eq(2, (int)count);

		query.disable_pattern(0);
		cursor.exec(&query, ts::tree_root_node(&doc.tree));
		count = 0;
		while (cursor.next_match(&match)) count++;
		test::eq(0, (int)count);
	}
	else
	{
		test::@check(false, "the query holds");
	}
}

fn void test_query_disables_a_capture() @test
{
	Doc doc = doc_parse("{\"a\": 1, \"b\": 2}");
	defer doc.release();
	if (try ts_query::Query query = make_query("(number) @n"))
	{
		defer query.release();
		ts_query_cursor::QueryCursor cursor = ts_query_cursor::query_cursor_new();
		defer cursor.release();

		query.disable_capture("n");
		cursor.exec(&query, ts::tree_root_node(&doc.tree));
		ts_query_cursor::QueryMatch match;
		uint count = 0;
		uint captures = 0;
		while (cursor.next_match(&match))
		{
			count++;
			captures += match.capture_count;
		}
		test::eq(2, (int)count);
		test::eq(0, (int)captures);

		query.enable_capture("n");
		cursor.exec(&query, ts::tree_root_node(&doc.tree));
		captures = 0;
		while (cursor.next_match(&match)) captures += match.capture_count;
		test::eq(2, (int)captures);
	}
	else
	{
		test::@check(false, "the query holds");
	}
}

fn void test_query_holds_to_a_match_limit() @test
{
	Doc doc = doc_parse("{\"a\": 1, \"b\": 2}");
	defer doc.release();
	if (try ts_query::Query query = make_query("(number)"))
	{
		defer query.release();
		ts_query_cursor::QueryCursor cursor = ts_query_cursor::query_cursor_new();
		defer cursor.release();

		cursor.set_match_limit(1);
		cursor.exec(&query, ts::tree_root_node(&doc.tree));
		ts_query_cursor::QueryMatch match;
		uint count = 0;
		while (cursor.next_match(&match)) count++;
		test::eq(1, (int)count);
		test::@check(cursor.did_exceed_match_limit(), "the cursor stopped at the limit");
	}
	else
	{
		test::@check(false, "the query holds");
	}
}
