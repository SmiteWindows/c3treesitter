module test_ts;
import std::core::dstring;
import std::core::string;
import std::core::test;
import ts;

<*
 Compare a name that a grammar owns with a piece of text. The name may be
 empty, an empty name never matches.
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
 Parse a piece of json and return its s expression. The tree is released
 right away, the s expression stays valid.
*>
fn ts::DString sexp_of(char[] source)
{
	Doc doc = doc_parse(source);
	ts::DString result = ts::node_sexp(ts::tree_root_node(&doc.tree));
	doc.release();
	return result;
}

fn void test_parse_object() @test
{
	ts::DString sexp = sexp_of("{\"a\": 1}");
	defer sexp.free();
	test::@check(sexp.str_view().compare_to("(document (object (pair key: (string (string_content)) value: (number))))") == 0, "object tree");
}

fn void test_parse_array() @test
{
	ts::DString sexp = sexp_of("[1, 2]");
	defer sexp.free();
	test::@check(sexp.str_view().compare_to("(document (array (number) (number)))") == 0, "array tree");
}

fn void test_parse_nested() @test
{
	ts::DString sexp = sexp_of("{\"a\": [1, {\"b\": null}]}");
	defer sexp.free();
	test::@check(sexp.str_view().compare_to("(document (object (pair key: (string (string_content)) value: (array (number) (object (pair key: (string (string_content)) value: (null)))))))") == 0, "nested tree");
}

fn void test_parse_scalars() @test
{
	{
		ts::DString sexp = sexp_of("true");
		defer sexp.free();
		test::@check(sexp.str_view().compare_to("(document (true))") == 0, "true");
	}
	{
		ts::DString sexp = sexp_of("false");
		defer sexp.free();
		test::@check(sexp.str_view().compare_to("(document (false))") == 0, "false");
	}
	{
		ts::DString sexp = sexp_of("null");
		defer sexp.free();
		test::@check(sexp.str_view().compare_to("(document (null))") == 0, "null");
	}
	{
		ts::DString sexp = sexp_of("12");
		defer sexp.free();
		test::@check(sexp.str_view().compare_to("(document (number))") == 0, "number");
	}
	{
		ts::DString sexp = sexp_of("-1.5e10");
		defer sexp.free();
		test::@check(sexp.str_view().compare_to("(document (number))") == 0, "float");
	}
}

fn void test_parse_matches_the_upstream_shape() @test
{
	{
		ts::DString sexp = sexp_of("{\"a\": [1, 2, {\"b\": null}], \"c\": true}");
		defer sexp.free();
		test::@check(sexp.str_view().compare_to("(document (object (pair key: (string (string_content)) value: (array (number) (number) (object (pair key: (string (string_content)) value: (null))))) (pair key: (string (string_content)) value: (true))))") == 0, "the tree has the same shape as the upstream runtime");
	}
}

fn void test_parse_string_with_escape() @test
{
	ts::DString sexp = sexp_of("\"a\\nb\"");
	defer sexp.free();
	test::@check(sexp.str_view().compare_to("(document (string (string_content) (escape_sequence) (string_content)))") == 0, "escape sequence");
}

fn void test_parse_empty_object_and_array() @test
{
	{
		ts::DString sexp = sexp_of("{}");
		defer sexp.free();
		test::@check(sexp.str_view().compare_to("(document (object))") == 0, "empty object");
	}
	{
		ts::DString sexp = sexp_of("[]");
		defer sexp.free();
		test::@check(sexp.str_view().compare_to("(document (array))") == 0, "empty array");
	}
}

fn void test_parse_comment_is_extra() @test
{
	ts::DString sexp = sexp_of("{\"a\": 1} // trailing comment");
	defer sexp.free();
	test::@check(sexp.str_view().contains("comment"), "the comment shows up in the tree");
	test::@check(sexp.str_view().contains("pair"), "the pair shows up in the tree");
}

fn void test_parse_error_is_reported() @test
{
	// The value is missing, the parser inserts the token that the grammar
	// wants to see. This is what the C runtime does as well.
	ts::DString sexp = sexp_of("{\"a\": }");
	defer sexp.free();
	test::@check(sexp.str_view().contains("MISSING number"), "the missing value shows up in the tree");
}

fn void test_parse_invalid_character_is_reported() @test
{
	ts::DString sexp = sexp_of("@");
	defer sexp.free();
	test::@check(sexp.str_view().contains("ERROR"), "the error shows up in the tree");
}

fn void test_parse_missing_brace_is_reported() @test
{
	// The brace is missing, the parser inserts it as a node without text.
	ts::DString sexp = sexp_of("{\"a\": 1");
	defer sexp.free();
	test::@check(sexp.str_view().contains("MISSING \"}\""), "the missing brace shows up in the tree");
}

fn void test_missing_node_is_marked() @test
{
	Doc doc = doc_parse("{\"a\": 1");
	defer doc.release();
	ts::Node root = ts::tree_root_node(&doc.tree);
	ts::Node? object = ts::node_child(root, 0);
	if (try Node item = object)
	{
		bool found = false;
		sz count = ts::node_child_count(item);
		for (sz i = 0; i < count; i++)
		{
			if (try ts::Node child = ts::node_child(item, i))
			{
				if (!child.is_missing()) continue;
				found = true;
				test::@check(child.start_byte() == child.end_byte(), "a missing node has no text");
				test::@check(child.has_error(), "a missing node is an error");
			}
		}
		test::@check(found, "the tree holds a missing node");
	}
	else
	{
		test::@check(false, "the object shows up");
	}
}

fn void test_node_children_and_fields() @test
{
	Doc doc = doc_parse("{\"a\": 1}");
	defer doc.release();
	ts::Node root = ts::tree_root_node(&doc.tree);

	test::eq(1, (int)ts::node_child_count(root));
	if (try ts::Node object = ts::node_child(root, 0))
	{
		test::@check(is_text(ts::node_type(object) ?? "", "object"), "the root holds an object");
		test::eq(1, (int)ts::node_named_child_count(object));

		// The object holds a brace, the pair and a closing brace.
		test::eq(3, (int)ts::node_child_count(object));
		if (try ts::Node pair = ts::node_child(object, 1))
		{
			test::@check(is_text(ts::node_type(pair) ?? "", "pair"), "the object holds a pair");
			test::eq(3, (int)ts::node_child_count(pair));
			test::@check(is_text(ts::node_field_name_for_child(pair, 0) ?? "", "key"), "the first child is the key");
			test::@check(is_text(ts::node_field_name_for_child(pair, 2) ?? "", "value"), "the third child is the value");
			if (try ts::Node key = ts::node_child(pair, 0))
			{
				test::@check(is_text(ts::node_type(key) ?? "", "string"), "the key is a string");
				test::eq(1, (int)ts::node_start_byte(key));
				test::eq(4, (int)ts::node_end_byte(key));
			}
			else
			{
				test::@check(false, "the pair holds a key");
			}
		}
		else
		{
			test::@check(false, "the object holds a pair");
		}
	}
	else
	{
		test::@check(false, "the root holds an object");
	}

	if (try ts::Node object = ts::node_child(root, 0))
	{
		if (try ts::Node pair = ts::node_child(object, 1))
		{
			if (try ts::Node parent = ts::node_parent(pair))
			{
				test::@check(is_text(ts::node_type(parent) ?? "", "object"), "the pair knows its parent");
			}
			else
			{
				test::@check(false, "the pair knows its parent");
			}
		}
	}
}

fn void test_node_siblings() @test
{
	Doc doc = doc_parse("[1, 2]");
	defer doc.release();
	ts::Node root = ts::tree_root_node(&doc.tree);
	if (try ts::Node array = ts::node_child(root, 0))
	{
		// The array holds a bracket, two numbers and a closing bracket.
		if (try ts::Node first = ts::node_child(array, 1))
		{
			if (try ts::Node second = ts::node_child(array, 3))
			{
				test::@check(is_text(ts::node_type(first) ?? "", "number"), "the first number is a number");
				test::@check(is_text(ts::node_type(second) ?? "", "number"), "the second number is a number");
				if (try ts::Node comma = ts::node_child(array, 2))
				{
					if (try ts::Node next = ts::node_next_sibling(first))
					{
						test::@check(ts::node_eq(next, comma), "the comma follows the first number");
					}
					if (try ts::Node after = ts::node_next_sibling(comma))
					{
						test::@check(ts::node_eq(after, second), "the second number follows the comma");
					}
					if (try ts::Node previous = ts::node_prev_sibling(second))
					{
						test::@check(ts::node_eq(previous, comma), "the comma comes before the second number");
					}
				}
			}
		}
	}
}

fn void test_byte_and_point_ranges() @test
{
	Doc doc = doc_parse("{\n  \"a\": 1\n}");
	defer doc.release();
	ts::Node root = ts::tree_root_node(&doc.tree);
	test::eq(0, (int)ts::node_start_byte(root));
	test::eq(12, (int)ts::node_end_byte(root));
	test::eq(0, (int)ts::node_start_point(root).row);
	test::eq(0, (int)ts::node_start_point(root).column);
}

fn void test_unicode_positions() @test
{
	Doc doc = doc_parse("{\"\u00e9\": 1}");
	defer doc.release();
	ts::Node root = ts::tree_root_node(&doc.tree);
	if (try ts::Node object = ts::node_child(root, 0))
	{
		if (try ts::Node pair = ts::node_child(object, 1))
		{
			if (try ts::Node key = ts::node_child(pair, 0))
			{
				// The key holds a quote, the two bytes of the letter and a quote.
				test::eq(5, (int)ts::node_end_byte(key));
			}
		}
	}
}

fn void test_cursor_walks_the_tree() @test
{
	Doc doc = doc_parse("{\"a\": 1}");
	defer doc.release();
	ts::Cursor cursor;
	cursor.init(&doc.tree);
	defer cursor.release();

	ts::Node root = cursor.current_node();
	test::@check(is_text(ts::node_type(root) ?? "", "document"), "the cursor starts at the root");

	test::@check(cursor.goto_first_child(), "the cursor moves to the object");
	test::@check(is_text(ts::node_type(cursor.current_node()) ?? "", "object"), "the cursor is on the object");

	test::@check(cursor.goto_first_child(), "the cursor moves to the brace");
	test::@check(is_text(ts::node_type(cursor.current_node()) ?? "", "{"), "the cursor is on the brace");

	test::@check(cursor.goto_next_sibling(), "the cursor moves to the pair");
	test::@check(is_text(ts::node_type(cursor.current_node()) ?? "", "pair"), "the cursor is on the pair");

	test::@check(cursor.goto_parent(), "the cursor moves back to the object");
	test::@check(is_text(ts::node_type(cursor.current_node()) ?? "", "object"), "the cursor is on the object again");

	test::@check(cursor.goto_parent(), "the cursor moves back to the root");
	test::@check(is_text(ts::node_type(cursor.current_node()) ?? "", "document"), "the cursor is on the root again");
	test::@check(!cursor.goto_parent(), "the root has no parent");
}

fn void test_node_error_flag() @test
{
	Doc good = doc_parse("{\"a\": 1}");
	test::@check(!ts::tree_has_error(&good.tree), "a valid document has no error");
	test::@check(!ts::node_has_error(ts::tree_root_node(&good.tree)), "the root of a valid document has no error");
	good.release();

	Doc bad = doc_parse("{\"a\": }");
	test::@check(ts::tree_has_error(&bad.tree), "a broken document holds an error");
	test::@check(ts::node_has_error(ts::tree_root_node(&bad.tree)), "the root of a broken document holds an error");
	bad.release();
}

fn void test_node_descendant_counts() @test
{
	Doc doc = doc_parse("{\"a\": 1}");
	defer doc.release();
	ts::Node root = ts::tree_root_node(&doc.tree);
	// object, brace, pair, string, quote, content, quote, colon, number, brace
	test::eq(10, (int)ts::node_descendant_count(root));
	// object, pair, string, content, number
	test::eq(5, (int)ts::node_named_descendant_count(root));

	if (try ts::Node object = ts::node_child(root, 0))
	{
		test::eq(9, (int)ts::node_descendant_count(object));
		test::eq(4, (int)ts::node_named_descendant_count(object));
	}
}

fn void test_descendant_for_byte_range() @test
{
	Doc doc = doc_parse("{\"a\": 1}");
	defer doc.release();
	ts::Node root = ts::tree_root_node(&doc.tree);

	// The letter sits inside the content of the string.
	if (try ts::Node content = ts::node_descendant_for_byte_range(root, 2, 3))
	{
		test::@check(is_text(ts::node_type(content) ?? "", "string_content"), "the range points at the content");
	}
	else
	{
		test::@check(false, "the range points at the content");
	}

	if (try ts::Node named = ts::node_named_descendant_for_byte_range(root, 2, 3))
	{
		test::@check(is_text(ts::node_type(named) ?? "", "string_content"), "the named range points at the content");
	}
	else
	{
		test::@check(false, "the named range points at the content");
	}

	// The number is the value of the pair.
	if (try ts::Node number = ts::node_named_descendant_for_byte_range(root, 6, 7))
	{
		test::@check(is_text(ts::node_type(number) ?? "", "number"), "the range points at the number");
	}
	else
	{
		test::@check(false, "the range points at the number");
	}
}

fn void test_cursor_goto_first_child_for_byte() @test
{
	Doc doc = doc_parse("{\"a\": 1}");
	defer doc.release();
	ts::Cursor cursor;
	cursor.init(&doc.tree);
	defer cursor.release();
	test::@check(cursor.goto_first_child_for_byte(2), "the cursor moves to the object");
	test::@check(is_text(ts::node_type(cursor.current_node()) ?? "", "object"), "the cursor is on the object");
	test::@check(!cursor.goto_first_child_for_byte(100), "there is no child beyond the end of the text");
}

fn void test_parser_can_be_reused() @test
{
	ts::Parser parser;
	parser.init(ts::json_language());
	defer parser.release();

	if (try ts::Tree first = parser.parse("[1]"))
	{
		ts::DString first_sexp = ts::node_sexp(ts::tree_root_node(&first));
		defer first_sexp.free();
		test::@check(first_sexp.str_view().compare_to("(document (array (number)))") == 0, "the first parse");
		first.release();
	}
	else
	{
		test::@check(false, "the first parse");
	}

	if (try ts::Tree second = parser.parse("{\"b\": 2}"))
	{
		ts::DString second_sexp = ts::node_sexp(ts::tree_root_node(&second));
		defer second_sexp.free();
		test::@check(second_sexp.str_view().compare_to("(document (object (pair key: (string (string_content)) value: (number))))") == 0, "the second parse");
		second.release();
	}
	else
	{
		test::@check(false, "the second parse");
	}

	parser.reset();
	if (try ts::Tree third = parser.parse("null"))
	{
		ts::DString third_sexp = ts::node_sexp(ts::tree_root_node(&third));
		defer third_sexp.free();
		test::@check(third_sexp.str_view().compare_to("(document (null))") == 0, "the parse after the reset");
		third.release();
	}
	else
	{
		test::@check(false, "the parse after the reset");
	}
}

fn void test_sexp_with_all_nodes() @test
{
	Doc doc = doc_parse("{\"a\": 1}");
	defer doc.release();
	ts::DString sexp = ts::node_sexp_all(ts::tree_root_node(&doc.tree));
	defer sexp.free();
	test::@check(sexp.str_view().contains("number"), "the named node shows up");
	test::@check(sexp.str_view().contains("{"), "the anonymous brace shows up");
}

fn void test_language_lookups() @test
{
	ts::Language language = ts::json_language();
	if (try ushort document = ts::language_symbol_for_name(language, "document", true))
	{
		test::@check(is_text(ts::language_symbol_name(language, document) ?? "", "document"), "the symbol name matches");
	}
	else
	{
		test::@check(false, "the document symbol is found");
	}
	test::@check((ts::language_symbol_for_name(language, "does_not_exist", true) ?? 0) == 0, "a symbol that does not exist is empty");
	if (try ushort key = ts::language_field_id_for_name(language, "key"))
	{
		test::eq(1, (int)key);
	}
	else
	{
		test::@check(false, "the key field is found");
	}
	if (try ushort value = ts::language_field_id_for_name(language, "value"))
	{
		test::eq(2, (int)value);
	}
	else
	{
		test::@check(false, "the value field is found");
	}
	test::@check((ts::language_field_id_for_name(language, "nope") ?? 0) == 0, "a field that does not exist is empty");
}

fn void test_language_tables() @test
{
	ts::Language language = ts::json_language();
	test::eq(15, (int)ts::language_abi_version(language));
	test::eq(25, (int)ts::language_symbol_count(language));
	test::eq(15, (int)ts::language_token_count(language));
	test::eq(32, (int)ts::language_state_count(language));
	test::eq(2, (int)ts::language_field_count(language));
	test::@check(is_text(ts::language_symbol_name(language, 15) ?? "", "document"), "the name of the document symbol");
}

fn void test_language_abi15() @test
{
	ts::Language language = ts::json_language();
	test::eq(15, (int)ts::language_abi_version(language));
	test::@check(is_text(ts::language_name(language) ?? "", "json"), "the grammar carries its name");
	ts::LanguageMetadata metadata = ts::language_metadata(language);
	test::eq(0, (int)metadata.major_version);
	test::eq(0, (int)metadata.minor_version);
	test::eq(0, (int)metadata.patch_version);
	ushort[] supertypes = ts::language_supertypes(language);
	test::eq(1, (int)supertypes.len);
	if (supertypes.len == 1)
	{
		ushort supertype = supertypes[0];
		test::@check(is_text(ts::language_symbol_name(language, supertype) ?? "", "_value"), "the supertype of the value");
		ushort[] subtypes = ts::language_subtypes(language, supertype);
		test::eq(7, (int)subtypes.len);
	}
	ushort[] none = ts::language_subtypes(language, 15);
	test::eq(0, (int)none.len);
	test::@check(!ts::language_is_reserved_word(language, 0, 0), "the json grammar has no reserved words");
}
