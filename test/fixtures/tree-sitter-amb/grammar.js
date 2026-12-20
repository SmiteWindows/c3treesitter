module.exports = grammar({
  name: 'amb',

  conflicts: $ => [
    [$.item, $.pair],
  ],

  rules: {
    source_file: $ => repeat($._item),
    _item: $ => choice($.item, $.pair),
    item: $ => 'a',
    pair: $ => seq('a', 'a'),
  }
});
