module probe_abi;

import std::io;
import ts_abi;

fn void main()
{
	ts_abi::TsLanguage* lang = ts_abi::tree_sitter_json();
	io::printfn("abi_version       = %d", (int)lang.abi_version);
	io::printfn("symbol_count     = %d", (int)lang.symbol_count);
	io::printfn("alias_count      = %d", (int)lang.alias_count);
	io::printfn("token_count      = %d", (int)lang.token_count);
	io::printfn("state_count      = %d", (int)lang.state_count);
	io::printfn("large_state_cnt  = %d", (int)lang.large_state_count);
	io::printfn("production_id    = %d", (int)lang.production_id_count);
	io::printfn("field_count      = %d", (int)lang.field_count);
	io::printfn("max_alias_len    = %d", (int)lang.max_alias_sequence_length);
	io::printfn("symbol_names[0]  = %s", (ZString)lang.symbol_names[0]);
	io::printfn("symbol_names[15] = %s", (ZString)lang.symbol_names[15]);
	io::printfn("field_names[1]   = %s", (ZString)lang.field_names[1]);
	io::printfn("name             = %s", (ZString)lang.name);
	io::printfn("supertype_count  = %d", (int)lang.supertype_count);
	io::printfn("metadata         = %d.%d.%d", (int)lang.metadata.major_version, (int)lang.metadata.minor_version, (int)lang.metadata.patch_version);
	io::printfn("reserved_set_max = %d", (int)lang.max_reserved_word_set_size);
	if (lang.supertype_count > 0)
	{
		ushort supertype = lang.supertype_symbols[0];
		ts_abi::MapSlice slice = lang.supertype_map_slices[supertype];
		io::printfn("supertype[0]     = %d", (int)supertype);
		io::printfn("subtype_count    = %d", (int)slice.length);
	}
	io::printfn("sizeof(TsLexer)  = %d", (int)ts_abi::TsLexer::size);
	io::printfn("sizeof(TsLang)   = %d", (int)ts_abi::TsLanguage::size);
}
