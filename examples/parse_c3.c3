<*
 Module parse_c3:

 A small tool that parses c3 files with the c3 grammar of the project. It
 prints the size of the tree, the number of visible descendants and the
 top level items of every file it is given.

 Usage:
	parse_c3 <file.c3> [file.c3 ...]
*>
module parse_c3;

import std::collections::list;
import std::core::mem;
import std::core::string;
import std::io;
import file_text;
import ts;

<*
 Parse one file and tell what is in it.
*>
fn void parse_one(ts::Parser* parser, String path)
{
	List{char} buffer;
	buffer.init(mem, 64);
	defer buffer.free();
	if (!file_text::read_file(path, &buffer))
	{
		io::printfn("%s: the file cannot be read", path);
		return;
	}
	char[] source = buffer.array_view();
	if (try ts::Tree tree = parser.parse(source))
	{
		defer tree.release();
		ts::Node root = ts::tree_root_node(&tree);
		io::printfn("%s: %d bytes, %d visible descendants, error: %s",
			path, (int)source.len, (int)ts::node_descendant_count(root),
			ts::tree_has_error(&tree) ? "yes" : "no");
		sz count = ts::node_child_count(root);
		for (sz i = 0; i < count; i++)
		{
			if (try ts::Node child = ts::node_child(root, i))
			{
				ts::Point point = ts::node_start_point(child);
				io::printfn("  %d:%d %s", (int)point.row + 1, (int)point.column + 1,
					(String)(ts::node_type(child) ?? "<unknown>"));
			}
		}
		return;
	}
	io::printfn("%s: the parse produced no tree", path);
}

fn void main(String[] args)
{
	if (args.len < 2)
	{
		io::printn("usage: parse_c3 <file.c3> [file.c3 ...]");
		return;
	}
	ts::Parser parser;
	parser.init(ts::c3_language());
	defer parser.release();
	for (usz i = 1; i < args.len; i++)
	{
		parse_one(&parser, args[i]);
	}
}
