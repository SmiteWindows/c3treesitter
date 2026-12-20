module.exports = grammar({
  name: 'ext',

  externals: $ => [
    $.raw_text,
  ],

  rules: {
    source_file: $ => repeat($._item),
    _item: $ => choice($.identifier, $.number, $.raw_text),
    identifier: $ => /[a-zA-Z_][a-zA-Z0-9_]*/,
    number: $ => /[0-9]+/,
  }
});
