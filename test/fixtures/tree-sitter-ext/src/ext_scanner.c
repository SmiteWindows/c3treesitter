#include "tree_sitter/parser.h"

#include <stdbool.h>
#include <stdint.h>

// The external token of this grammar, the number is the position of the
// token in the externals list of the grammar.
enum TokenType {
  RAW_TEXT,
};

// The scanner keeps no state of its own, the payload is empty.
void *tree_sitter_ext_external_scanner_create(void) { return NULL; }

void tree_sitter_ext_external_scanner_destroy(void *payload) { (void)payload; }

unsigned tree_sitter_ext_external_scanner_serialize(void *payload, char *buffer) {
  (void)payload;
  (void)buffer;
  return 0;
}

void tree_sitter_ext_external_scanner_deserialize(void *payload, const char *buffer, unsigned length) {
  (void)payload;
  (void)buffer;
  (void)length;
}

// Scan a raw text block that starts with @@ and ends with @@.
bool tree_sitter_ext_external_scanner_scan(void *payload, TSLexer *lexer, const bool *valid_symbols) {
  (void)payload;

  if (!valid_symbols[RAW_TEXT]) return false;

  while (lexer->lookahead == ' ' || lexer->lookahead == '\n' || lexer->lookahead == '\t') {
    lexer->advance(lexer, true);
  }

  if (lexer->lookahead != '@') return false;
  lexer->advance(lexer, false);
  if (lexer->lookahead != '@') return false;
  lexer->advance(lexer, false);

  while (!lexer->eof(lexer)) {
    if (lexer->lookahead == '@') {
      lexer->advance(lexer, false);
      if (lexer->lookahead == '@') {
        lexer->advance(lexer, false);
        lexer->result_symbol = RAW_TEXT;
        lexer->mark_end(lexer);
        return true;
      }
      continue;
    }
    lexer->advance(lexer, false);
  }

  return false;
}
