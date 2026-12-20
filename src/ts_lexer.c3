<*
 Module ts_lexer:

 The lexer of the runtime. A generated grammar drives this module through
 the TSLexer header, the runtime keeps the position of the token that is
 being scanned and hands the finished token to the parser.

 The text comes either from a piece of memory or from a callback that
 gives the text piece by piece. The whole text is never needed at once,
 the lexer asks for more text when it reaches the end of what it has.
*>
module ts_lexer;
import std::collections::list;
import std::core::mem;
import ts_abi;

<*
 A position in the source text, the column counts bytes.
*>
struct Point
{
	uint row;
	uint column;
}

<*
 True when the first point stands at or before the second one.
*>
fn bool point_at_or_before(Point first, Point second)
{
	if (first.row != second.row) return first.row < second.row;
	return first.column <= second.column;
}

<*
 True when the first point stands at or after the second one.
*>
fn bool point_at_or_after(Point first, Point second)
{
	if (first.row != second.row) return first.row > second.row;
	return first.column >= second.column;
}

<*
 The encodings that an input can use. The runtime reads utf8 only, the
 other encodings are refused.
*>
const uint INPUT_ENCODING_UTF8 = 0;
const uint INPUT_ENCODING_UTF16LE = 1;
const uint INPUT_ENCODING_UTF16BE = 2;

<*
 A source of text for the parser. The read function gives back a piece of
 the text and the number of bytes that the piece holds. The piece stays
 valid until the next call of the read function.
*>
alias InputReadFn = fn char*(void* payload, uint byte_index, Point position, uint* bytes_read);

<*
 A source of text that the parser reads while it parses.
*>
struct Input
{
	void* payload;
	InputReadFn read;
	uint encoding;
}

<*
 One decoded utf8 code point.
*>
struct CodePoint
{
	uint size;
	int value;
}

<*
 The state of the lexer. The TSLexer header has to stay the first member,
 the grammar only ever sees a pointer to it and the callbacks recover the
 lexer from that pointer.
*>
struct Lexer
{
	ts_abi::TsLexer data;
	char[] source;
	uint length;
	Input* input;
	List{char} buffer;
	uint buffer_length;
	Point buffer_point;
	bool buffer_done;
	uint current_byte;
	Point current_point;
	uint known_byte;
	Point known_point;
	uint token_start_byte;
	Point token_start_point;
	uint token_end_byte;
	Point token_end_point;
	bool token_end_marked;
	uint lookahead_size;
	bool at_eof;
}

<*
 Decode one utf8 code point. Invalid input decodes to -1 and consumes a
 single byte, the same way the C runtime does it.
*>
fn CodePoint decode_utf8(char[] bytes)
{
	CodePoint result;
	result.size = 0;
	result.value = -1;
	if (!bytes.len) return result;
	char first = bytes[0];
	if (first < 0x80)
	{
		result.size = 1;
		result.value = (int)first;
		return result;
	}
	usz length = 0;
	int value = 0;
	if ((first & 0xE0) == 0xC0)
	{
		length = 2;
		value = first & 0x1F;
	}
	else if ((first & 0xF0) == 0xE0)
	{
		length = 3;
		value = first & 0x0F;
	}
	else if ((first & 0xF8) == 0xF0)
	{
		length = 4;
		value = first & 0x07;
	}
	else
	{
		result.size = 1;
		return result;
	}
	if (bytes.len < length)
	{
		result.size = 1;
		return result;
	}
	for (usz i = 1; i < length; i++)
	{
		char byte = bytes[i];
		if ((byte & 0xC0) != 0x80)
		{
			result.size = 1;
			return result;
		}
		value = (value << 6) | (byte & 0x3F);
	}
	result.size = (uint)length;
	result.value = value;
	return result;
}

<*
 Prepare the lexer for a piece of source text.
*>
fn void Lexer.init(&self, char[] source)
{
	self.input = null;
	self.source = source;
	self.length = (uint)source.len;
	if (!self.buffer.is_initialized())
	{
		self.buffer.init(mem, 64);
	}
	else
	{
		self.buffer.clear();
	}
	self.buffer_length = 0;
	self.buffer_point = (Point){};
	self.buffer_done = true;
	self.reset_state(0);
}

<*
 Prepare the lexer for a source of text that comes from a callback.
*>
fn void Lexer.init_input(&self, Input* input)
{
	self.input = input;
	self.source = (char[]){};
	self.length = 0;
	if (!self.buffer.is_initialized())
	{
		self.buffer.init(mem, 64);
	}
	else
	{
		self.buffer.clear();
	}
	self.buffer_length = 0;
	self.buffer_point = (Point){};
	self.buffer_done = false;
	self.reset_state(0);
}

<*
 Release the buffer of the lexer.
*>
fn void Lexer.release(&self)
{
	if (self.buffer.is_initialized()) self.buffer.free();
}

<*
 Put the lexer in the state that it starts in.
*>
fn void Lexer.reset_state(&self, uint byte)
{
	self.current_byte = byte;
	self.current_point = (Point){};
	self.known_byte = 0;
	self.known_point = (Point){};
	self.token_start_byte = byte;
	self.token_start_point = self.current_point;
	self.token_end_byte = byte;
	self.token_end_point = self.current_point;
	self.token_end_marked = false;
	self.lookahead_size = 0;
	self.at_eof = false;
	self.data.lookahead = 0;
	self.data.result_symbol = 0;
	self.data.advance = &ts_lexer_advance;
	self.data.mark_end = &ts_lexer_mark_end;
	self.data.get_column = &ts_lexer_get_column;
	self.data.is_at_included_range_start = &ts_lexer_range_start;
	self.data.eof = &ts_lexer_eof;
	self.data.log = &ts_lexer_log;
}

<*
 The number of bytes that the lexer has.
*>
fn uint Lexer.text_length(&self)
{
	if (self.input) return self.buffer_length;
	return self.length;
}

<*
 The bytes that the lexer has. The slice points into the buffer of the
 lexer, it stays valid until the lexer asks for more text.
*>
fn char[] Lexer.text(&self)
{
	if (self.input)
	{
		if (!self.buffer_length) return (char[]){};
		return self.buffer.array_view()[0..self.buffer_length - 1];
	}
	return self.source;
}

<*
 Ask the input for more text. The bytes are added to the buffer of the
 lexer, the function stops when the input has nothing more to give.
*>
fn bool Lexer.fill(&self, uint needed)
{
	if (!self.input) return false;
	if (self.buffer_done) return false;
	while (self.buffer_length < needed)
	{
		uint read = 0;
		char* chunk = self.input.read(self.input.payload, self.buffer_length, self.buffer_point, &read);
		if (!chunk || !read)
		{
			self.buffer_done = true;
			break;
		}
		for (uint i = 0; i < read; i++)
		{
			char byte = chunk[i];
			self.buffer.push(byte);
			if (byte == '\n')
			{
				self.buffer_point.row++;
				self.buffer_point.column = 0;
			}
			else
			{
				self.buffer_point.column++;
			}
		}
		self.buffer_length += read;
	}
	return self.buffer_length >= needed;
}

<*
 Move the lexer to a byte offset. The point of the place is worked out
 from the point that the lexer knows already, the lexer mostly moves
 forward so that the work stays small.
*>
fn void Lexer.reset(&self, uint byte)
{
	if (self.input) self.fill(byte);
	if (byte >= self.known_byte)
	{
		self.move_point(self.known_byte, byte, self.known_point);
	}
	else
	{
		// The lexer goes back, the point has to be worked out from the
		// start of the text.
		self.move_point(0, byte, (Point){});
	}
	self.current_byte = byte;
	self.at_eof = false;
	self.load_lookahead();
}

<*
 Work out the point of a byte offset. The walk starts at the byte that
 the point belongs to.
*>
fn void Lexer.move_point(&self, uint from, uint to, Point point)
{
	char[] text = self.text();
	uint limit = self.text_length();
	uint end = to < limit ? to : limit;
	for (uint i = from; i < end; i++)
	{
		if (text[i] == '\n')
		{
			point.row++;
			point.column = 0;
		}
		else
		{
			point.column++;
		}
	}
	self.known_byte = end;
	self.known_point = point;
	self.current_point = point;
}

<*
 Start a new token at the current position.
*>
fn void Lexer.start(&self)
{
	self.token_start_byte = self.current_byte;
	self.token_start_point = self.current_point;
	self.token_end_byte = self.current_byte;
	self.token_end_point = self.current_point;
	self.token_end_marked = false;
	self.data.result_symbol = 0;
	self.load_lookahead();
}

<*
 Mark the end of the token, the grammar calls this when it accepts a
 token and it may call it more than once for a longer match.
*>
fn void Lexer.mark_end(&self)
{
	self.token_end_byte = self.current_byte;
	self.token_end_point = self.current_point;
	self.token_end_marked = true;
}

<*
 Finish the token. A scanner that does not mark the end of its token leaves
 the end of the token at the place the scanner stopped, that is where the
 token ends.
*>
fn void Lexer.finish(&self)
{
	if (self.token_end_marked) return;
	self.token_end_byte = self.current_byte;
	self.token_end_point = self.current_point;
	self.token_end_marked = true;
}

<*
 Read the character that follows the current position.
*>
fn void Lexer.load_lookahead(&self)
{
	// A code point takes at most four bytes, the lexer asks for enough
	// text to be able to read one.
	if (self.input) self.fill(self.current_byte + 4);
	uint length = self.text_length();
	if (self.current_byte >= length)
	{
		self.at_eof = true;
		self.lookahead_size = 1;
		self.data.lookahead = 0;
		return;
	}
	char[] text = self.text();
	CodePoint code_point = decode_utf8(text[self.current_byte..length - 1]);
	self.lookahead_size = code_point.size;
	self.data.lookahead = code_point.value;
}

<*
 Consume the current character. When skip is set the character is not
 part of the token, that is how the grammar skips whitespace.
*>
fn void ts_lexer_advance(ts_abi::TsLexer* self, bool skip)
{
	Lexer* lexer = (Lexer*)self;
	if (lexer.at_eof) return;
	if (lexer.data.lookahead == '\n')
	{
		lexer.current_point.row++;
		lexer.current_point.column = 0;
	}
	else
	{
		lexer.current_point.column += lexer.lookahead_size;
	}
	lexer.current_byte += lexer.lookahead_size;
	if (skip)
	{
		lexer.token_start_byte = lexer.current_byte;
		lexer.token_start_point = lexer.current_point;
	}
	lexer.load_lookahead();
}

fn void ts_lexer_mark_end(ts_abi::TsLexer* self)
{
	Lexer* lexer = (Lexer*)self;
	lexer.mark_end();
}

fn uint ts_lexer_get_column(ts_abi::TsLexer* self)
{
	Lexer* lexer = (Lexer*)self;
	return lexer.current_point.column;
}

fn bool ts_lexer_range_start(ts_abi::TsLexer* self)
{
	(void)self;
	return false;
}

fn bool ts_lexer_eof(ts_abi::TsLexer* self)
{
	Lexer* lexer = (Lexer*)self;
	if (lexer.current_byte < lexer.text_length()) return false;
	if (lexer.input) return lexer.buffer_done;
	return true;
}

fn void ts_lexer_log(ts_abi::TsLexer* self, char* format)
{
	(void)self;
	(void)format;
}
