<*
 Module test_limits:

 The tests of the limits of the parser. The parser can be told that it
 may only take a certain time or that it may only do a certain amount of
 work, it gives up when the limit is reached.
*>
module test_limits;
import std::core::dstring;
import std::core::mem;
import std::core::string;
import std::core::test;
import ts;

<*
 Build a text that holds an array with many items.
*>
fn ts::DString many_items()
{
	ts::DString source;
	source.init(mem);
	source.append_char('[');
	for (int i = 0; i < 2000; i++)
	{
		if (i > 0) source.append_char(',');
		source.appendf("%d", i);
	}
	source.append_char(']');
	return source;
}

<*
 A parse that does too much work gives up and says so.
*>
fn void test_parse_gives_up_at_the_operation_limit() @test
{
	ts::DString source = many_items();
	defer source.free();

	ts::Parser parser;
	parser.init(ts::json_language());
	defer parser.release();
	ts::parser_set_operation_limit(&parser, 10);

	bool gave_up = true;
	if (try ts::Tree tree = parser.parse(source.str_view()))
	{
		defer tree.release();
		gave_up = false;
	}
	test::@check(gave_up, "the parse gives up");
	test::@check(ts::parser_did_hit_operation_limit(&parser), "the parser says that it did too much work");
	test::@check(!ts::parser_did_time_out(&parser), "the parser did not run out of time");
}

<*
 A parse that takes too long gives up and says so.
*>
fn void test_parse_gives_up_at_the_timeout() @test
{
	ts::DString source = many_items();
	defer source.free();

	ts::Parser parser;
	parser.init(ts::json_language());
	defer parser.release();
	ts::parser_set_timeout_micros(&parser, 1);

	bool gave_up = true;
	if (try ts::Tree tree = parser.parse(source.str_view()))
	{
		defer tree.release();
		gave_up = false;
	}
	test::@check(gave_up, "the parse gives up");
	test::@check(ts::parser_did_time_out(&parser), "the parser says that it ran out of time");
	test::@check(!ts::parser_did_hit_operation_limit(&parser), "the parser did not do too much work");
}

<*
 A parse without a limit goes on as it did before.
*>
fn void test_parse_without_a_limit_works() @test
{
	ts::DString source = many_items();
	defer source.free();

	ts::Parser parser;
	parser.init(ts::json_language());
	defer parser.release();

	if (try ts::Tree tree = parser.parse(source.str_view()))
	{
		defer tree.release();
		test::@check(!ts::tree_has_error(&tree), "the text is parsed without an error");
		test::@check(!ts::parser_did_time_out(&parser), "the parser did not run out of time");
		test::@check(!ts::parser_did_hit_operation_limit(&parser), "the parser did not do too much work");
	}
	else
	{
		test::@check(false, "the text is parsed");
	}
}
