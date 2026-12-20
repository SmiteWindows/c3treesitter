<*
 Module ts_language:

 The read only view on the tables of a generated grammar. Everything that
 needs to know about symbols, states, actions, aliases or fields goes
 through this module.

 A grammar is a plain value, the tables stay owned by the generated
 parser and are never copied.
*>
module ts_language;
import std::core::string;
import ts_abi;

<*
 A decoded parse action. The C union stores the shift and the reduce
 payload in the same bytes, both are decoded here so that the caller does
 not have to care about the union.
*>
struct Action
{
	uint type;
	ushort state;
	bool extra;
	bool repetition;
	char child_count;
	ushort symbol;
	short dynamic_precedence;
	ushort production_id;
}

<*
 The actions that a state declares for one symbol.
*>
struct TableEntry
{
	uint actions_offset;
	uint action_count;
	bool reusable;
}

<*
 A grammar with all of its tables decoded on demand.
*>
struct Language
{
	TsLanguage* raw;
}

<*
 Wrap the tables of a generated grammar.
*>
fn Language language_from_raw(TsLanguage* raw) => (Language){ .raw = raw };

fn uint Language.abi_version(&self) => self.raw.abi_version;
fn uint Language.symbol_count(&self) => self.raw.symbol_count;
fn uint Language.alias_count(&self) => self.raw.alias_count;
fn uint Language.token_count(&self) => self.raw.token_count;
fn uint Language.state_count(&self) => self.raw.state_count;
fn uint Language.large_state_count(&self) => self.raw.large_state_count;
fn uint Language.production_id_count(&self) => self.raw.production_id_count;
fn uint Language.field_count(&self) => self.raw.field_count;
fn ushort Language.max_alias_sequence_length(&self) => self.raw.max_alias_sequence_length;

<*
 The name of a symbol. The text is owned by the grammar, it must not be
 released by the caller.
*>
fn String? Language.symbol_name(&self, ushort symbol)
{
	if (symbol == ts_abi::TS_BUILTIN_SYM_ERROR) return "ERROR";
	if (symbol == ts_abi::TS_BUILTIN_SYM_ERROR_REPEAT) return "_ERROR";
	if (symbol >= self.raw.symbol_count) return NOT_FOUND~;
	return text_of(self.raw.symbol_names[symbol]);
}

<*
 The name of a field. The text is owned by the grammar, it must not be
 released by the caller.
*>
fn String? Language.field_name(&self, ushort field_id)
{
	if (!self.raw.field_count) return NOT_FOUND~;
	if (!field_id || field_id > self.raw.field_count) return NOT_FOUND~;
	return text_of(self.raw.field_names[field_id]);
}

<*
 The visibility flags of a symbol.
*>
fn ts_abi::SymbolMetadata Language.symbol_metadata(&self, ushort symbol)
{
	ts_abi::SymbolMetadata result;
	if (symbol == ts_abi::TS_BUILTIN_SYM_ERROR)
	{
		result.visible = true;
		result.named = true;
		result.supertype = false;
		return result;
	}
	if (symbol == ts_abi::TS_BUILTIN_SYM_ERROR_REPEAT)
	{
		result.visible = false;
		result.named = false;
		result.supertype = false;
		return result;
	}
	if (symbol >= self.raw.symbol_count)
	{
		result.visible = false;
		result.named = false;
		result.supertype = false;
		return result;
	}
	ts_abi::SymbolMetadata* metadata = (ts_abi::SymbolMetadata*)self.raw.symbol_metadata;
	return metadata[symbol];
}

<*
 The symbol that the outside world sees for an internal symbol.
*>
fn ushort Language.public_symbol(&self, ushort symbol)
{
	if (symbol == ts_abi::TS_BUILTIN_SYM_ERROR) return symbol;
	if (symbol >= self.raw.symbol_count) return 0;
	return self.raw.public_symbol_map[symbol];
}

<*
 The kinds of symbol that a grammar knows.
*>
const uint SYMBOL_TYPE_REGULAR = 0;
const uint SYMBOL_TYPE_ANONYMOUS = 1;
const uint SYMBOL_TYPE_SUPERTYPE = 2;
const uint SYMBOL_TYPE_AUXILIARY = 3;

<*
 The kind of a symbol: a regular named symbol, an anonymous token, a
 supertype or a hidden helper symbol.
*>
fn uint Language.symbol_type(&self, ushort symbol)
{
	ts_abi::SymbolMetadata metadata = self.symbol_metadata(symbol);
	if (metadata.named && metadata.visible) return SYMBOL_TYPE_REGULAR;
	if (metadata.visible) return SYMBOL_TYPE_ANONYMOUS;
	if (metadata.supertype) return SYMBOL_TYPE_SUPERTYPE;
	return SYMBOL_TYPE_AUXILIARY;
}

<*
 The symbol with the given name. The name of a symbol that the grammar
 does not know is empty.
*>
fn ushort? Language.symbol_for_name(&self, String name, bool is_named)
{
	for (ushort i = 0; i < self.raw.symbol_count; i++)
	{
		ts_abi::SymbolMetadata metadata = self.symbol_metadata(i);
		if ((!metadata.visible && !metadata.supertype) || metadata.named != is_named) continue;
		char* symbol_name = self.raw.symbol_names[i];
		if (!symbol_name) continue;
		if (!same_text(symbol_name, name)) continue;
		return self.public_symbol(i);
	}
	return NOT_FOUND~;
}

<*
 The number of the field with the given name. The name of a field that
 the grammar does not know is empty.
*>
fn ushort? Language.field_id_for_name(&self, String name)
{
	for (ushort i = 1; i <= (ushort)self.raw.field_count; i++)
	{
		char* field_name = self.raw.field_names[i];
		if (!field_name) continue;
		if (!same_text(field_name, name)) continue;
		return i;
	}
	return NOT_FOUND~;
}

<*
 The text of a NUL terminated string, the text stays owned by the
 grammar.
*>
fn String? text_of(char* value)
{
	if (!value) return NOT_FOUND~;
	usz length = 0;
	while (value[length] != 0) length++;
	return (String)value[:length];
}

<*
 True when a NUL terminated text and a piece of text have the same bytes.
*>
fn bool same_text(char* first, String second)
{
	usz length = 0;
	while (first[length] != 0) length++;
	if (length != second.len) return false;
	for (usz i = 0; i < length; i++)
	{
		if (first[i] != second.ptr[i]) return false;
	}
	return true;
}

<*
 Look up the table value of a symbol in a state. For a terminal the value
 is an index into the action table, for a non terminal it is the next
 state.
*>
fn ushort Language.lookup(&self, ushort state, ushort symbol)
{
	if (state >= self.raw.large_state_count)
	{
		uint index = self.raw.small_parse_table_map[state - self.raw.large_state_count];
		ushort* data = &self.raw.small_parse_table[index];
		ushort group_count = *data;
		data = data + 1;
		for (uint i = 0; i < group_count; i++)
		{
			ushort section_value = *data;
			data = data + 1;
			ushort symbol_count = *data;
			data = data + 1;
			for (uint j = 0; j < symbol_count; j++)
			{
				ushort entry = *data;
				data = data + 1;
				if (entry == symbol) return section_value;
			}
		}
		return 0;
	}
	return self.raw.parse_table[state * self.raw.symbol_count + symbol];
}

<*
 The actions that a state declares for a symbol.
*>
fn TableEntry Language.table_entry(&self, ushort state, ushort symbol)
{
	TableEntry result;
	result.actions_offset = 0;
	result.action_count = 0;
	result.reusable = false;
	if (symbol == ts_abi::TS_BUILTIN_SYM_ERROR) return result;
	if (symbol == ts_abi::TS_BUILTIN_SYM_ERROR_REPEAT) return result;
	uint action_index = self.lookup(state, symbol);
	char* base = (char*)self.raw.parse_actions;
	uint offset = action_index * ts_abi::TS_ACTION_SIZE;
	result.action_count = (uint)(char)base[offset];
	result.reusable = (char)base[offset + 1] != 0;
	result.actions_offset = offset + ts_abi::TS_ACTION_SIZE;
	return result;
}

<*
 Decode one action of a table entry.
*>
fn Action Language.action(&self, TableEntry entry, uint index)
{
	char* base = (char*)self.raw.parse_actions;
	uint offset = entry.actions_offset + index * ts_abi::TS_ACTION_SIZE;
	Action action;
	action.type = (uint)(char)base[offset];
	action.state = ts_abi::read_u16(base, offset + 2);
	action.extra = (char)base[offset + 4] != 0;
	action.repetition = (char)base[offset + 5] != 0;
	action.child_count = (char)base[offset + 1];
	action.symbol = ts_abi::read_u16(base, offset + 2);
	action.dynamic_precedence = (short)ts_abi::read_u16(base, offset + 4);
	action.production_id = ts_abi::read_u16(base, offset + 6);
	return action;
}

<*
 The state that follows a symbol in a state.
*>
fn ushort Language.next_state(&self, ushort state, ushort symbol)
{
	if (symbol == ts_abi::TS_BUILTIN_SYM_ERROR) return 0;
	if (symbol == ts_abi::TS_BUILTIN_SYM_ERROR_REPEAT) return 0;
	if (symbol >= self.raw.symbol_count) return 0;
	if (state >= self.raw.state_count) return 0;
	if (symbol < self.raw.token_count)
	{
		TableEntry entry = self.table_entry(state, symbol);
		if (entry.action_count > 0)
		{
			Action action = self.action(entry, entry.action_count - 1);
			if (action.type == ts_abi::TS_ACTION_SHIFT)
			{
				return action.extra ? state : action.state;
			}
		}
		return 0;
	}
	return self.lookup(state, symbol);
}

<*
 The state that a plain shift of the symbol leads to. The state is zero
 when the state does not shift the symbol, when the shift is an extra or
 when the shift leads back to the same state.
*>
fn ushort Language.shift_state(&self, ushort state, ushort symbol)
{
	if (symbol >= self.raw.token_count) return 0;
	TableEntry entry = self.table_entry(state, symbol);
	if (!entry.action_count) return 0;
	Action action = self.action(entry, entry.action_count - 1);
	if (action.type != ts_abi::TS_ACTION_SHIFT) return 0;
	if (action.extra) return 0;
	if (!action.state || action.state == state) return 0;
	return action.state;
}

<*
 True when the state declares a reduce action for the symbol.
*>
fn bool Language.has_reduce_action(&self, ushort state, ushort symbol)
{
	TableEntry entry = self.table_entry(state, symbol);
	for (uint i = 0; i < entry.action_count; i++)
	{
		if (self.action(entry, i).type == ts_abi::TS_ACTION_REDUCE) return true;
	}
	return false;
}

<*
 True when the state knows the symbol at all, it has a shift or a reduce
 action for it. The keyword of a grammar is only used when the state of
 the parser knows it.
*>
fn bool Language.has_actions(&self, ushort state, ushort symbol)
{
	if (symbol == ts_abi::TS_BUILTIN_SYM_ERROR) return false;
	if (symbol == ts_abi::TS_BUILTIN_SYM_ERROR_REPEAT) return false;
	if (symbol >= self.raw.symbol_count) return false;
	return self.table_entry(state, symbol).action_count > 0;
}

<*
 The alias of the child at the given structural index of a production.
 A production id of zero means that the production has no aliases.
*>
fn ushort Language.alias_at(&self, ushort production_id, sz child_index)
{
	if (production_id == 0) return 0;
	if (self.raw.alias_sequences == null) return 0;
	ushort* sequences = self.raw.alias_sequences;
	return sequences[(usz)production_id * (usz)self.raw.max_alias_sequence_length + (usz)child_index];
}

<*
 The field map of a production, the returned slice points into the tables
 of the grammar.
*>
fn ts_abi::FieldMapEntry[] Language.field_map(&self, ushort production_id)
{
	ts_abi::FieldMapEntry[] empty;
	if (self.raw.field_count == 0) return empty;
	if (self.raw.field_map_slices == null) return empty;
	if (production_id >= self.raw.production_id_count) return empty;
	ts_abi::MapSlice* slices = (ts_abi::MapSlice*)self.raw.field_map_slices;
	ts_abi::MapSlice slice = slices[production_id];
	if (slice.length == 0) return empty;
	ts_abi::FieldMapEntry* entries = (ts_abi::FieldMapEntry*)self.raw.field_map_entries;
	return entries[slice.index .. slice.index + slice.length - 1];
}

<*
 The lexer state that a parse state uses. An ABI 15 lexer mode holds
 three 16 bit values, so one mode is six bytes.
*>
fn ushort Language.lex_state(&self, ushort state)
{
	if (self.raw.lex_modes == null) return 0;
	char* base = (char*)self.raw.lex_modes;
	return ts_abi::read_u16(base, (uint)state * 6);
}

<*
 The external lexer state that a parse state uses.
*>
fn ushort Language.external_lex_state(&self, ushort state)
{
	if (self.raw.lex_modes == null) return 0;
	char* base = (char*)self.raw.lex_modes;
	return ts_abi::read_u16(base, (uint)state * 6 + 2);
}

<*
 The reserved word set that a parse state uses, zero when the state has
 no reserved words.
*>
fn ushort Language.reserved_word_set_id(&self, ushort state)
{
	if (self.raw.lex_modes == null) return 0;
	char* base = (char*)self.raw.lex_modes;
	return ts_abi::read_u16(base, (uint)state * 6 + 4);
}

<*
 True when the symbol is a reserved word in the given parse state.
*>
fn bool Language.is_reserved_word(&self, ushort state, ushort symbol)
{
	if (self.raw.reserved_words == null) return false;
	ushort set_id = self.reserved_word_set_id(state);
	if (!set_id) return false;
	uint start = (uint)set_id * (uint)self.raw.max_reserved_word_set_size;
	uint end = start + (uint)self.raw.max_reserved_word_set_size;
	for (uint i = start; i < end; i++)
	{
		if (self.raw.reserved_words[i] == symbol) return true;
		if (self.raw.reserved_words[i] == 0) break;
	}
	return false;
}

<*
 The external tokens that a state allows. The list is empty when the
 state does not use the external scanner.
*>
fn bool* Language.external_tokens(&self, ushort external_lex_state)
{
	if (!self.raw.external_scanner_states) return null;
	if (!external_lex_state) return null;
	return self.raw.external_scanner_states + ((usz)external_lex_state * (usz)self.raw.external_token_count);
}

<*
 The symbol that an external token stands for.
*>
fn ushort Language.external_token_symbol(&self, ushort index)
{
	if (!self.raw.external_scanner_symbol_map) return 0;
	return self.raw.external_scanner_symbol_map[index];
}

<*
 True when the grammar has an external scanner.
*>
fn bool Language.has_external_scanner(&self) => self.raw.external_scanner_scan != null;

<*
 The name of the grammar, it is owned by the grammar.
*>
fn String? Language.language_name(&self)
{
	return text_of(self.raw.name);
}

<*
 The semantic version of the grammar.
*>
fn ts_abi::LanguageMetadata Language.metadata(&self)
{
	return self.raw.metadata;
}

<*
 The supertypes of the grammar, the slice is owned by the grammar.
*>
fn ushort[] Language.supertypes(&self)
{
	ushort[] empty;
	if (!self.raw.supertype_count) return empty;
	return self.raw.supertype_symbols[:self.raw.supertype_count];
}

<*
 The subtypes of a supertype, the slice is owned by the grammar. The
 slice is empty when the symbol is not a supertype.
*>
fn ushort[] Language.subtypes(&self, ushort supertype)
{
	ushort[] empty;
	if ((uint)supertype >= self.raw.symbol_count + self.raw.alias_count) return empty;
	if (!self.symbol_metadata(supertype).supertype) return empty;
	if (self.raw.supertype_map_slices == null) return empty;
	ts_abi::MapSlice slice = self.raw.supertype_map_slices[supertype];
	if (!slice.length) return empty;
	return self.raw.supertype_map_entries[slice.index .. slice.index + slice.length - 1];
}
