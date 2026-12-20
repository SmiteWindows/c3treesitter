<*
 Module ts_abi:

 The binary layout of the tables that a generated tree-sitter grammar hands
 out. The runtime only ever talks to a grammar through these tables, so
 every field declared here has to match the C layout byte for byte.

 The runtime targets ABI 15 only, so the layout below is the ABI 15
 layout of the C struct TSLanguage, byte for byte. The tail of the struct
 carries the language name, the reserved word sets, the supertype map and
 the semantic version, all of them ABI 15 additions.
*>
module ts_abi;

<*
 The end of input symbol, every grammar uses index 0 for it.
*>
const ushort TS_BUILTIN_SYM_END = 0;

<*
 The symbol that marks an error node.
*>
const ushort TS_BUILTIN_SYM_ERROR = 0xFFFF;

<*
 The symbol that marks a repeated error node.
*>
const ushort TS_BUILTIN_SYM_ERROR_REPEAT = 0xFFFE;

<*
 The parse action kinds, they match the C enum TSParseActionType.
*>
const uint TS_ACTION_SHIFT = 0;
const uint TS_ACTION_REDUCE = 1;
const uint TS_ACTION_ACCEPT = 2;
const uint TS_ACTION_RECOVER = 3;

<*
 The size of one parse action and of one parse action entry, both are
 unions of eight bytes in the C header.
*>
const uint TS_ACTION_SIZE = 8;

alias LexAdvanceFn = fn void(TsLexer*, bool);
alias LexMarkEndFn = fn void(TsLexer*);
alias LexGetColumnFn = fn uint(TsLexer*);
alias LexRangeStartFn = fn bool(TsLexer*);
alias LexEofFn = fn bool(TsLexer*);
alias LexLogFn = fn void(TsLexer*, char*);
alias LexFn = fn bool(TsLexer*, ushort);
<*
 The lexer that reads the keywords of a grammar, it reads the text of a
 word a second time and tells when the word is a keyword.
*>
alias KeywordLexFn = fn bool(TsLexer*, ushort);

<*
 The callbacks of an external scanner. A grammar that needs more than the
 generated lexer can hand the work to these functions, they match the C
 struct TSLanguage external scanner.
*>
alias ExternalScannerCreateFn = fn void*();
alias ExternalScannerDestroyFn = fn void(void*);
alias ExternalScannerScanFn = fn bool(void*, TsLexer*, bool*);
alias ExternalScannerSerializeFn = fn uint(void*, char*);
alias ExternalScannerDeserializeFn = fn void(void*, char*, uint);

<*
 The lexer header that a generated grammar talks to. The layout has to
 match the C struct TSLexer exactly.
*>
struct TsLexer
{
	int lookahead;
	ushort result_symbol;
	LexAdvanceFn advance;
	LexMarkEndFn mark_end;
	LexGetColumnFn get_column;
	LexRangeStartFn is_at_included_range_start;
	LexEofFn eof;
	LexLogFn log;
}

<*
 The visibility flags of one symbol, matches TSSymbolMetadata.
*>
struct SymbolMetadata
{
	bool visible;
	bool named;
	bool supertype;
}

<*
 One field mapping, matches TSFieldMapEntry.
*>
struct FieldMapEntry
{
	ushort field_id;
	char child_index;
	bool inherited;
}

<*
 A slice into the field map table, matches TSMapSlice.
*>
struct MapSlice
{
	ushort index;
	ushort length;
}

<*
 The semantic version of a grammar, matches the C struct
 TSLanguageMetadata. Only ABI 15 grammars carry it.
*>
struct LanguageMetadata
{
	ichar major_version;
	ichar minor_version;
	ichar patch_version;
}

<*
 The tables of a generated grammar, matches the C struct TSLanguage.
 The nested external scanner struct is flattened, all of its members are
 pointers so the layout stays the same.
*>
struct TsLanguage
{
	uint abi_version;
	uint symbol_count;
	uint alias_count;
	uint token_count;
	uint external_token_count;
	uint state_count;
	uint large_state_count;
	uint production_id_count;
	uint field_count;
	ushort max_alias_sequence_length;
	ushort* parse_table;
	ushort* small_parse_table;
	uint* small_parse_table_map;
	void* parse_actions;
	char** symbol_names;
	char** field_names;
	void* field_map_slices;
	void* field_map_entries;
	void* symbol_metadata;
	ushort* public_symbol_map;
	ushort* alias_map;
	ushort* alias_sequences;
	void* lex_modes;
	LexFn lex_fn;
	KeywordLexFn keyword_lex_fn;
	ushort keyword_capture_token;
	bool* external_scanner_states;
	ushort* external_scanner_symbol_map;
	ExternalScannerCreateFn external_scanner_create;
	ExternalScannerDestroyFn external_scanner_destroy;
	ExternalScannerScanFn external_scanner_scan;
	ExternalScannerSerializeFn external_scanner_serialize;
	ExternalScannerDeserializeFn external_scanner_deserialize;
	ushort* primary_state_ids;
	char* name;
	ushort* reserved_words;
	ushort max_reserved_word_set_size;
	uint supertype_count;
	ushort* supertype_symbols;
	MapSlice* supertype_map_slices;
	ushort* supertype_map_entries;
	LanguageMetadata metadata;
}

<*
 The entry point that every generated grammar exports.
*>
extern fn TsLanguage* tree_sitter_json() @cname("tree_sitter_json");

<*
 The entry point of the c3 grammar that ships with the project. It is the
 grammar of the c3 language itself.
*>
extern fn TsLanguage* tree_sitter_c3() @cname("tree_sitter_c3");

<*
 The entry point of the grammar of the test fixture that has an
 external scanner.
*>
extern fn TsLanguage* tree_sitter_ext() @cname("tree_sitter_ext");

<*
 The entry point of the grammar of the test fixture that has a conflict.
*>
extern fn TsLanguage* tree_sitter_amb() @cname("tree_sitter_amb");

<*
 Read a little endian 16 bit value out of a byte buffer. The parse tables
 are read byte wise so that no unaligned access is needed.
*>
fn ushort read_u16(char* base, uint offset)
{
	return (ushort)((uint)(char)base[offset] | ((uint)(char)base[offset + 1] << 8));
}

<*
 Read a little endian 32 bit value out of a byte buffer.
*>
fn uint read_u32(char* base, uint offset)
{
	return (uint)(char)base[offset]
		| ((uint)(char)base[offset + 1] << 8)
		| ((uint)(char)base[offset + 2] << 16)
		| ((uint)(char)base[offset + 3] << 24);
}
