%token NUMBER
%left '+'
%%
input: expression;
expression: NUMBER | expression '+' expression | '(' expression ')';
%%
