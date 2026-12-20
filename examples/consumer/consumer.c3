module consumer;

import std::core::string;
import std::io;
import ts;

fn void main()
{
	ts::Parser parser;
	parser.init(ts::json_language());
	defer parser.release();

	if (try ts::Tree tree = parser.parse("{\"key\": [1, 2]}"))
	{
		defer tree.release();
		ts::DString sexp = ts::node_sexp(ts::tree_root_node(&tree));
		defer sexp.free();
		io::printfn("consumer: %s", (String)sexp.str_view());
		return;
	}
	io::printn("consumer: no tree");
}
