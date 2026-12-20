module test_regex;
import std::core::string;
import std::core::test;
import ts_regex;

<*
 True when the pattern compiles, the pattern is thrown away right away.
*>
fn bool can_compile(String pattern)
{
	if (try ts_regex::Regex regex = ts_regex::regex_compile(pattern))
	{
		defer regex.release();
		return true;
	}
	return false;
}

<*
 True when the pattern matches somewhere in the text.
*>
fn bool matches(String pattern, String text)
{
	if (try ts_regex::Regex regex = ts_regex::regex_compile(pattern))
	{
		defer regex.release();
		return ts_regex::regex_search(&regex, text);
	}
	return false;
}

<*
 The text that a group of the last match took.
*>
fn String? capture(String pattern, String text, usz group)
{
	if (try ts_regex::Regex regex = ts_regex::regex_compile(pattern))
	{
		defer regex.release();
		if (!ts_regex::regex_search(&regex, text))
		{
			return NOT_FOUND~;
		}
		return ts_regex::regex_capture(&regex, group);
	}
	return NOT_FOUND~;
}

<*
 True when a group did not take part in the last match.
*>
fn bool capture_is_missing(String pattern, String text, usz group)
{
	if (try ts_regex::Regex regex = ts_regex::regex_compile(pattern))
	{
		defer regex.release();
		if (!ts_regex::regex_search(&regex, text))
		{
			return true;
		}
		return !@ok(ts_regex::regex_capture(&regex, group));
	}
	return true;
}

fn void test_literal() @test
{
	test::@check(matches("abc", "xxabcxx"), "a literal is found in the text");
	test::@check(!matches("abc", "abd"), "a literal that is not there is not found");
	test::@check(!matches("abc", "ab"), "a literal that is too long is not found");
	test::@check(matches("", "abc"), "the empty pattern is found everywhere");
}

fn void test_search() @test
{
	test::@check(matches("bcd", "abcde"), "the pattern does not have to cover the whole text");
	test::@check(matches("bc", "abc"), "the pattern may sit in the middle of the text");
	test::@check(!matches("xyz", "abc"), "a pattern that is not there is not found");
	if (try String found = capture("b", "abcb", 0))
	{
		test::@check(found.compare_to("b") == 0, "the leftmost match is the one that is found");
	}
	else
	{
		test::@check(false, "the leftmost match is the one that is found");
	}
}

fn void test_any() @test
{
	test::@check(matches("a.c", "abc"), "the dot takes one character");
	test::@check(!matches("^a.c$", "ac"), "the dot takes exactly one character");
	test::@check(matches(".", "x"), "the dot takes a character");
	test::@check(!matches(".", "\n"), "the dot does not take a newline");
	test::@check(!matches("^a.c$", "a\nc"), "the dot does not take a newline in the middle");
}

fn void test_repetition() @test
{
	test::@check(matches("^a*$", ""), "the star may match nothing");
	test::@check(matches("a*$", "bbb"), "the star may match nothing in front of other text");
	test::@check(matches("^a*$", "aaa"), "the star takes the characters that it can");
	test::@check(!matches("^a+$", ""), "the plus needs one character");
	test::@check(matches("^a+$", "aaa"), "the plus takes the characters");
	test::@check(!matches("^a+$", "bbb"), "the plus needs the character that it asks for");
	test::@check(matches("^a?b$", "b"), "the question mark may match nothing");
	test::@check(matches("^a?b$", "ab"), "the question mark may match the character");
	test::@check(!matches("^a?b$", "aab"), "the question mark does not take a character that is not there");
}

fn void test_anchors() @test
{
	test::@check(matches("^abc", "abc"), "the start of the text");
	test::@check(!matches("^abc", "xabc"), "the start of the text is not the start of a line");
	test::@check(matches("abc$", "xabc"), "the end of the text");
	test::@check(!matches("abc$", "abcx"), "the end of the text is not the end of a line");
	test::@check(matches("^abc$", "abc"), "both ends of the text");
	test::@check(!matches("^abc$", "abcd"), "both ends of the text at the same time");
}

fn void test_classes() @test
{
	test::@check(matches("[a-z]+", "abc123"), "a class of letters");
	test::@check(!matches("^[a-z]+$", "abc123"), "a class of letters does not take a number");
	test::@check(matches("[^0-9]", "a"), "a class that is negated takes a letter");
	test::@check(!matches("^[^0-9]$", "5"), "a class that is negated does not take a number");
	test::@check(matches("[a-cx-z]", "b"), "a class with ranges");
	test::@check(!matches("^[a-cx-z]$", "d"), "a class with ranges leaves the gap alone");
	test::@check(matches("[\\]]", "]"), "a class can hold a bracket");
	test::@check(!matches("^[a-z]$", "Q"), "a class of letters does not take a capital without (?i)");
	test::@check(matches("[-a]", "-"), "a class can hold a dash");
	test::@check(matches("[a-]", "-"), "a dash at the end of a class is a dash");
}

fn void test_alternation() @test
{
	test::@check(matches("cat|dog", "hotdog"), "the second side of the bar");
	test::@check(matches("cat|dog", "hotcat"), "the first side of the bar");
	test::@check(!matches("cat|dog", "hotbird"), "neither side of the bar");
	test::@check(matches("^(cat|dog)s$", "dogs"), "a group around a choice");
	test::@check(!matches("^(cat|dog)s$", "cows"), "a group around a choice that is not there");
}

fn void test_groups() @test
{
	if (try String whole = capture("(ab)+", "xxababab", 0))
	{
		test::@check(whole.compare_to("ababab") == 0, "the whole match is taken");
	}
	else
	{
		test::@check(false, "the whole match is taken");
	}
	if (try String group = capture("(ab)+", "xxababab", 1))
	{
		test::@check(group.compare_to("ab") == 0, "the group takes the last round");
	}
	else
	{
		test::@check(false, "the group takes the last round");
	}
	if (try String group = capture("(a)(b)", "ab", 2))
	{
		test::@check(group.compare_to("b") == 0, "the second group takes its own text");
	}
	else
	{
		test::@check(false, "the second group takes its own text");
	}
	test::@check(capture_is_missing("(a)|(b)", "b", 1), "a group that did not take part is empty");
	test::@check(!capture_is_missing("(a)|(b)", "b", 2), "the group that took part is not empty");
}

fn void test_shorthand_classes() @test
{
	test::@check(matches("\\d+", "abc123"), "digits");
	test::@check(matches("^\\d+$", "123"), "only digits");
	test::@check(!matches("^\\d+$", "12a"), "a letter is not a digit");
	test::@check(matches("\\w+", "hello_world"), "word characters");
	test::@check(!matches("^\\w+$", "hello world"), "a space is not a word character");
	test::@check(matches("^\\s+$", " \t\n"), "space characters");
	test::@check(matches("^\\D$", "a"), "not a digit");
	test::@check(!matches("^\\D$", "5"), "a digit is not not a digit");
	test::@check(matches("^\\W$", "!"), "not a word character");
	test::@check(!matches("^\\W$", "a"), "a letter is not not a word character");
	test::@check(matches("^\\S$", "a"), "not a space");
	test::@check(!matches("^\\S$", " "), "a space is not not a space");
	test::@check(matches("^[\\d]+$", "123"), "a class with a shorthand");
	test::@check(matches("^[\\w\\s]+$", "a b"), "a class with two shorthands");
	test::@check(matches("^[^\\d]+$", "abc"), "a class with a shorthand that is negated");
}

fn void test_ignore_case() @test
{
	test::@check(matches("(?i)hello", "HELLO"), "the pattern does not care about the case");
	test::@check(!matches("hello", "HELLO"), "the pattern does care about the case without (?i)");
	test::@check(matches("(?i)hello", "HeLLo"), "the pattern does not care about the case");
	test::@check(matches("abc(?i)def", "abcDEF"), "(?i) holds from the place where it stands");
	test::@check(!matches("abc(?i)def", "ABCdef"), "the part before (?i) still cares about the case");
	test::@check(matches("(?i)[a-z]+", "ABC"), "a class does not care about the case either");
}

fn void test_greedy_and_lazy() @test
{
	if (try String greedy = capture("(<.+>)", "<a><b>", 1))
	{
		test::@check(greedy.compare_to("<a><b>") == 0, "the greedy repetition takes as much as it can");
	}
	else
	{
		test::@check(false, "the greedy repetition takes as much as it can");
	}
	if (try String lazy = capture("(<.+?>)", "<a><b>", 1))
	{
		test::@check(lazy.compare_to("<a>") == 0, "the lazy repetition takes as little as it can");
	}
	else
	{
		test::@check(false, "the lazy repetition takes as little as it can");
	}
	if (try String greedy = capture("(a*)", "aaa", 1))
	{
		test::@check(greedy.compare_to("aaa") == 0, "the greedy star takes all the characters");
	}
	else
	{
		test::@check(false, "the greedy star takes all the characters");
	}
	if (try String lazy = capture("(a*?)", "aaa", 1))
	{
		test::@check(lazy.compare_to("") == 0, "the lazy star takes nothing");
	}
	else
	{
		test::@check(false, "the lazy star takes nothing");
	}
}

fn void test_bounded_repetition() @test
{
	test::@check(matches("^a{3}$", "aaa"), "exactly three characters");
	test::@check(!matches("^a{3}$", "aa"), "too few characters");
	test::@check(!matches("^a{3}$", "aaaa"), "too many characters");
	test::@check(matches("^a{2,}$", "aaaa"), "two characters or more");
	test::@check(!matches("^a{2,}$", "a"), "two characters or more needs two");
	test::@check(matches("^a{2,3}$", "aa"), "two or three characters takes two");
	test::@check(matches("^a{2,3}$", "aaa"), "two or three characters takes three");
	test::@check(!matches("^a{2,3}$", "a"), "two or three characters needs two");
	test::@check(!matches("^a{2,3}$", "aaaa"), "two or three characters takes three");
	if (try String taken = capture("^(a{2,3})$", "aaa", 1))
	{
		test::@check(taken.compare_to("aaa") == 0, "the capture shows how many characters were taken");
	}
	else
	{
		test::@check(false, "the capture shows how many characters were taken");
	}
}

fn void test_broken_patterns() @test
{
	test::@check(!can_compile("("), "a group that is not closed");
	test::@check(!can_compile("abc)"), "a group that is closed too early");
	test::@check(!can_compile("[a-z"), "a class that is not closed");
	test::@check(!can_compile("a{2"), "a repetition that is not closed");
	test::@check(!can_compile("a{x}"), "a repetition without a number");
	test::@check(!can_compile("abc\\"), "a pattern that ends with a backslash");
	test::@check(!can_compile("*abc"), "a repetition without a piece in front of it");
	test::@check(!can_compile("a**"), "two repetitions behind each other");
	test::@check(!can_compile("(?x)abc"), "an unknown group");
	test::@check(can_compile("a{2,3}"), "a repetition with a number is fine");
	test::@check(can_compile("(?i)abc"), "the group that ignores the case is fine");
}

fn void test_pathological_pattern() @test
{
	// the pattern walks back and forth over the text, the engine gives up
	// instead of running for a long time
	test::@check(!matches("(a*)*b", "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"), "the pattern gives up instead of running for ever");
	test::@check(matches("(a*)*b", "aaaab"), "the pattern still finds the text that it looks for");
	test::@check(matches("(a*)*b", "b"), "the pattern finds the text that it looks for");
	test::@check(!matches("(a|a)*b", "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"), "the pattern gives up instead of running for ever");
}

fn void test_bytes_and_not_characters() @test
{
	// the engine works on bytes, a character outside of ascii takes as many
	// bytes as it takes in the text
	test::@check(matches("caf\u00e9", "xxcaf\u00e9"), "a character outside of ascii is a number of bytes");
	test::@check(!matches("^.$", "\u00e9"), "the dot takes one byte and not one character");
	test::@check(matches("^..$", "\u00e9"), "two bytes are two characters for the dot");
}
