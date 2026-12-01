// Altrobyte Blocks: the same blocks written as an Arduino sketch (C++), 28 Nov 2026. Founder: "output coding python ki
// jagah Arduino me hona chahiye". The page shows this sketch; Run still sends the MicroPython version (ab_blocks.js) so
// it starts at once over USB or Bluetooth. The sketch uses the Altrobyte Arduino library (arduino/Altrobyte), whose
// functions match runtime/altrobyte.py one for one, so it also compiles and runs from the Arduino IDE.
// Loaded after ab_blocks.js (the block definitions); touches only Blockly.
(function (root) {
  const Blockly = root.Blockly;
  const A = new Blockly.CodeGenerator('Arduino');
  const O = { ATOMIC: 0, CALL: 1, UNARY: 2, MUL: 3, ADD: 4, REL: 6, EQ: 7, AND: 11, OR: 12, COND: 13, ASSIGN: 14, NONE: 99 };
  A.INDENT = '  ';
  // a + b + c, not (a + b) + c; the right side of - and / asks for a tighter order below, so a - (b + c) keeps its brackets
  A.ORDER_OVERRIDES = [[O.ADD, O.ADD], [O.MUL, O.MUL], [O.AND, O.AND], [O.OR, O.OR], [O.UNARY, O.UNARY]];
  A.addReservedWords('setup,loop,ab,P1,P2,P3,P4,P5,P6,HIGH,LOW,INPUT,OUTPUT,String,Serial,Wire,int,long,float,double,bool,boolean,char,byte,' +
    'void,const,static,unsigned,signed,short,auto,true,false,if,else,for,while,do,switch,case,default,break,continue,return,goto,new,delete,' +
    'class,struct,union,enum,public,private,protected,template,typename,this,operator,sizeof,namespace,using,try,catch,throw,volatile,register,' +
    'delay,millis,micros,random,randomSeed,constrain,map,min,max,abs,round,ceil,floor,pow,sqrt,fmod,sin,cos,tan,digitalRead,digitalWrite,' +
    'analogRead,analogWrite,pinMode,tone,noTone,pulseIn,PI');

  const typeOf = (blk) => {
    if (!blk) return 'float';
    const c = blk.outputConnection && blk.outputConnection.getCheck();
    if (blk.type === 'variables_get') return A.varTypes_[A.getVariableName(blk.getFieldValue('VAR'))] || 'float';
    if (c && c.includes('String')) return 'String';
    if (c && c.includes('Boolean')) return 'bool';
    return 'float';
  };

  A.init = function (ws) {
    Object.getPrototypeOf(this).init.call(this, ws);
    this.definitions_ = Object.create(null);
    this.functionNames_ = Object.create(null);
    this.setup_ = ''; this.loop_ = '';
    if (!this.nameDB_) this.nameDB_ = new Blockly.Names(this.RESERVED_WORDS_);
    else this.nameDB_.reset();
    this.nameDB_.setVariableMap(ws.getVariableMap());
    this.nameDB_.populateVariables(ws);
    this.nameDB_.populateProcedures(ws);
    // C++ needs a type for every variable: text if it is ever set to text, true/false if only to true/false, else a number
    this.varTypes_ = {};
    const sets = ws.getAllBlocks(false).filter((b) => b.type === 'variables_set');
    for (let pass = 0; pass < 2; pass++) for (const b of sets) {
      const name = this.getVariableName(b.getFieldValue('VAR'));
      const t = typeOf(b.getInputTargetBlock('VALUE'));
      if (t === 'String' || !this.varTypes_[name]) this.varTypes_[name] = t;
    }
    const params = new Set();
    ws.getAllBlocks(false).filter((b) => /^procedures_def/.test(b.type)).forEach((b) => b.getVars().forEach((v) => params.add(this.getVariableName(v))));
    const decl = [];
    for (const v of Blockly.Variables.allUsedVarModels(ws)) {
      const name = this.getVariableName(v.getId());
      if (params.has(name) && !sets.some((s) => this.getVariableName(s.getFieldValue('VAR')) === name)) continue;
      const t = this.varTypes_[name] || 'float';
      decl.push(`${t} ${name}${t === 'String' ? '' : t === 'bool' ? ' = false' : ' = 0'};`);
    }
    if (decl.length) this.definitions_.variables = decl.join('\n');
  };

  A.finish = function (code) {
    const defs = Object.values(this.definitions_);
    const loose = code.trim() ? this.prefixLines(code.trim() + '\n', this.INDENT) : '';
    const out = '// Made with Altrobyte Blocks\n// Board: ESP32 brain block (ESP32 Dev Module)\n' +
      '// Arduino IDE: needs the Altrobyte library once\n' +
      '#include <Altrobyte.h>\n\n' + (defs.length ? defs.join('\n\n') + '\n\n' : '') +
      'void setup() {\n' + this.INDENT + 'ab.begin();\n' + this.setup_ + loose + '}\n\n' +
      'void loop() {\n' + (this.loop_ || '') + '}\n';
    Object.getPrototypeOf(this).finish.call(this, code);
    this.nameDB_.reset();
    return out;
  };

  A.scrubNakedValue = (line) => line + ';\n';
  A.quote_ = (s) => '"' + String(s).replace(/\\/g, '\\\\').replace(/"/g, '\\"').replace(/\n/g, '\\n') + '"';
  A.scrub_ = function (block, code, thisOnly) {
    const next = block.nextConnection && block.nextConnection.targetBlock();
    return code + (next && !thisOnly ? this.blockToCode(next) : '');
  };

  const f = A.forBlock;
  const v = (b, name, order, dflt) => A.valueToCode(b, name, order) || dflt;
  const P = (b, field) => 'P' + b.getFieldValue(field || 'PORT');
  const q = (s) => A.quote_(s);
  const HL = (s) => (s === 'on' ? 'HIGH' : 'LOW');
  const isInt = (s) => /^-?\d+$/.test(s);
  // seconds in the blocks, milliseconds in Arduino: 0.5 becomes 500, a value becomes value * 1000
  const ms = (b, name, dflt) => {
    const s = v(b, name, O.MUL, dflt);
    return /^-?\d+(\.\d+)?$/.test(s) ? String(Math.round(parseFloat(s) * 1000)) : `${s} * 1000`;
  };
  const st = (s) => s + ';\n';
  const call = (s) => [s, O.CALL];

  // ---- the Altrobyte blocks ----
  f.ab_start = function (b) {
    // the blocks before "repeat forever" run once (setup), the ones inside it run again and again (loop)
    let blk = b.getInputTargetBlock('DO');
    while (blk) {
      if (blk.type === 'ab_forever' && blk.isEnabled()) { A.loop_ = A.statementToCode(blk, 'DO'); break; }
      A.setup_ += A.prefixLines(A.blockToCode(blk, true), A.INDENT);
      blk = blk.getNextBlock();
    }
    return '';
  };
  f.ab_forever = (b) => 'while (true) {\n' + A.statementToCode(b, 'DO') + '}\n';
  f.ab_wait = (b) => st(`delay(${ms(b, 'SECONDS', '1')})`);
  f.ab_print = (b) => st(`Serial.println(${v(b, 'TEXT', O.NONE, '""')})`);
  f.ab_seconds = () => ['millis() / 1000.0', O.MUL];
  f.ab_button = (b) => call(`ab.button(${P(b)})`);
  f.ab_knob = (b) => call(`ab.knob(${P(b)})`);
  f.ab_light = (b) => call(`ab.light(${P(b)})`);
  f.ab_soil = (b) => call(`ab.soil(${P(b)})`);
  f.ab_motion = (b) => call(`ab.motion(${P(b)})`);
  f.ab_distance = (b) => call(`ab.distance(${P(b)})`);
  f.ab_temperature = (b) => call(`ab.temperature(${P(b)})`);
  f.ab_humidity = (b) => call(`ab.humidity(${P(b)})`);
  f.ab_line = (b) => call(`ab.line(${P(b)}, ${q(b.getFieldValue('SIDE'))})`);
  f.ab_led = (b) => st(`ab.led(${P(b)}, ${HL(b.getFieldValue('STATE'))})`);
  f.ab_rgb = (b) => st(`ab.rgb(${P(b)}, ${q(b.getFieldValue('COLOUR'))})`);
  f.ab_traffic = (b) => st(`ab.traffic(${P(b)}, ${q(b.getFieldValue('SHOW'))})`);
  f.ab_buzzer = (b) => st(`ab.buzzer(${P(b)}, ${HL(b.getFieldValue('STATE'))})`);
  f.ab_beep = (b) => st(`ab.beep(${P(b)}, ${q(b.getFieldValue('TONE'))}, ${ms(b, 'SECONDS', '0.2')})`);
  f.ab_relay = (b) => st(`ab.relay(${P(b)}, ${HL(b.getFieldValue('STATE'))})`);
  f.ab_screen = (b) => st(`ab.screen(${b.getFieldValue('LINE')}, ${v(b, 'TEXT', O.NONE, '""')})`);
  f.ab_screen_clear = () => st('ab.screenClear()');
  f.ab_servo = (b) => st(`ab.servo(${P(b)}, ${v(b, 'ANGLE', O.NONE, '90')})`);
  f.ab_motor = (b) => st(`ab.motor(${P(b)}, ${v(b, 'SPEED', O.NONE, '0')})`);
  f.ab_motor_stop = (b) => st(`ab.motor(${P(b)}, 0)`);
  f.ab_car_setup = (b) => st(`ab.carSetup(${q(b.getFieldValue('KIND'))}, ${P(b, 'LEFT')}, ${P(b, 'RIGHT')})`);
  f.ab_car = (b) => st(`ab.car(${q(b.getFieldValue('DIR'))}, ${v(b, 'SPEED', O.NONE, '60')})`);
  f.ab_car_for = (b) => st(`ab.car(${q(b.getFieldValue('DIR'))})`) + st(`delay(${ms(b, 'SECONDS', '1')})`) + st('ab.carStop()');
  f.ab_car_stop = () => st('ab.carStop()');
  f.ab_altron = (b) => st(`ab.altron(${q(b.getFieldValue('MOVE'))})`);
  f.ab_altron_joint = (b) => st(`ab.altronJoint(${q(b.getFieldValue('JOINT'))}, ${v(b, 'ANGLE', O.NONE, '90')})`);

  // ---- logic ----
  f.controls_if = function (b) {
    let n = 0, code = '';
    do {
      code += (n ? ' else if (' : 'if (') + v(b, 'IF' + n, O.NONE, 'false') + ') {\n' + A.statementToCode(b, 'DO' + n) + '}';
      n++;
    } while (b.getInput('IF' + n));
    if (b.getInput('ELSE')) code += ' else {\n' + A.statementToCode(b, 'ELSE') + '}';
    return code + '\n';
  };
  f.logic_compare = function (b) {
    const op = { EQ: '==', NEQ: '!=', LT: '<', LTE: '<=', GT: '>', GTE: '>=' }[b.getFieldValue('OP')];
    const ord = op === '==' || op === '!=' ? O.EQ : O.REL;
    return [`${v(b, 'A', ord, '0')} ${op} ${v(b, 'B', ord, '0')}`, ord];
  };
  f.logic_operation = function (b) {
    const and = b.getFieldValue('OP') === 'AND', ord = and ? O.AND : O.OR;
    return [`${v(b, 'A', ord, 'false')} ${and ? '&&' : '||'} ${v(b, 'B', ord, 'false')}`, ord];
  };
  f.logic_negate = (b) => ['!' + v(b, 'BOOL', O.UNARY, 'false'), O.UNARY];
  f.logic_boolean = (b) => [b.getFieldValue('BOOL') === 'TRUE' ? 'true' : 'false', O.ATOMIC];

  // ---- loops ----
  f.controls_repeat_ext = function (b) {
    const i = A.nameDB_.getDistinctName('i', Blockly.Names.NameType.VARIABLE);
    return `for (int ${i} = 0; ${i} < ${v(b, 'TIMES', O.REL, '0')}; ${i}++) {\n` + A.statementToCode(b, 'DO') + '}\n';
  };
  f.controls_repeat = f.controls_repeat_ext;
  f.controls_whileUntil = function (b) {
    const until = b.getFieldValue('MODE') === 'UNTIL';
    const cond = until ? '!' + v(b, 'BOOL', O.UNARY, 'false') : v(b, 'BOOL', O.NONE, 'false');
    return `while (${cond}) {\n` + A.statementToCode(b, 'DO') + '}\n';
  };
  f.controls_for = function (b) {
    const x = A.getVariableName(b.getFieldValue('VAR'));
    const from = v(b, 'FROM', O.ASSIGN, '0'), to = v(b, 'TO', O.REL, '0'), by = v(b, 'BY', O.ASSIGN, '1');
    const num = (s) => /^-?\d+(\.\d+)?$/.test(s);
    let test;
    if (num(from) && num(to)) test = parseFloat(from) <= parseFloat(to) ? `${x} <= ${to}` : `${x} >= ${to}`;
    else test = `(${from} <= ${to}) ? ${x} <= ${to} : ${x} >= ${to}`;
    let step = by;
    if (num(by)) {
      let s = Math.abs(parseFloat(by));
      if (num(from) && num(to) && parseFloat(from) > parseFloat(to)) s = -s;
      step = s === 1 ? null : String(s);
      return `for (${x} = ${from}; ${test}; ${step === null ? x + '++' : step === '-1' ? x + '--' : s < 0 ? `${x} -= ${-s}` : `${x} += ${step}`}) {\n` + A.statementToCode(b, 'DO') + '}\n';
    }
    return `for (${x} = ${from}; ${test}; ${x} += (${from} <= ${to}) ? abs(${by}) : -abs(${by})) {\n` + A.statementToCode(b, 'DO') + '}\n';
  };
  f.controls_flow_statements = (b) => (b.getFieldValue('FLOW') === 'BREAK' ? 'break;\n' : 'continue;\n');

  // ---- maths ----
  f.math_number = (b) => {
    const n = Number(b.getFieldValue('NUM'));
    return [String(n), n < 0 ? O.UNARY : O.ATOMIC];
  };
  f.math_arithmetic = function (b) {
    const op = b.getFieldValue('OP');
    if (op === 'POWER') return [`pow(${v(b, 'A', O.NONE, '0')}, ${v(b, 'B', O.NONE, '0')})`, O.CALL];
    const [sym, ord] = { ADD: ['+', O.ADD], MINUS: ['-', O.ADD], MULTIPLY: ['*', O.MUL], DIVIDE: ['/', O.MUL] }[op];
    let a = v(b, 'A', ord, '0');
    const c = v(b, 'B', op === 'MINUS' || op === 'DIVIDE' ? ord - 1 : ord, '0');
    if (op === 'DIVIDE' && isInt(a) && isInt(c)) a += '.0';   // 7 / 2 is 3 in C++; 7.0 / 2 is 3.5, as in the blocks
    return [`${a} ${sym} ${c}`, ord];
  };
  f.math_random_int = (b) => {
    const to = v(b, 'TO', O.ADD, '100');
    return [`random(${v(b, 'FROM', O.NONE, '0')}, ${isInt(to) ? parseInt(to, 10) + 1 : to + ' + 1'})`, O.CALL];
  };
  f.math_round = (b) => [`${{ ROUND: 'round', ROUNDUP: 'ceil', ROUNDDOWN: 'floor' }[b.getFieldValue('OP')]}(${v(b, 'NUM', O.NONE, '0')})`, O.CALL];
  f.math_modulo = (b) => [`(long)${v(b, 'DIVIDEND', O.UNARY, '0')} % (long)${v(b, 'DIVISOR', O.UNARY, '1')}`, O.MUL + 0.5];
  f.math_constrain = (b) => [`constrain(${v(b, 'VALUE', O.NONE, '0')}, ${v(b, 'LOW', O.NONE, '0')}, ${v(b, 'HIGH', O.NONE, '0')})`, O.CALL];

  // ---- text ----
  f.text = (b) => [q(b.getFieldValue('TEXT')), O.ATOMIC];
  f.text_join = function (b) {
    const parts = [];
    for (let i = 0; i < b.itemCount_; i++) {
      // String(...) first, so + joins text instead of adding numbers
      const s = A.valueToCode(b, 'ADD' + i, parts.length ? O.MUL : O.NONE);
      if (s) parts.push(parts.length ? s : `String(${s})`);
    }
    if (!parts.length) return ['""', O.ATOMIC];
    return [parts.join(' + '), O.ADD];
  };

  // ---- variables ----
  f.variables_get = (b) => [A.getVariableName(b.getFieldValue('VAR')), O.ATOMIC];
  f.variables_set = (b) => st(`${A.getVariableName(b.getFieldValue('VAR'))} = ${v(b, 'VALUE', O.ASSIGN, '0')}`);
  f.math_change = (b) => st(`${A.getVariableName(b.getFieldValue('VAR'))} += ${v(b, 'DELTA', O.ASSIGN, '1')}`);

  // ---- my blocks (functions) ----
  function procedure(b) {
    const name = A.getProcedureName(b.getFieldValue('NAME'));
    const args = b.getVars().map((x) => 'float ' + A.getVariableName(x));
    let body = A.statementToCode(b, 'STACK');
    let type = 'void';
    if (b.getInput('RETURN')) {
      type = typeOf(b.getInputTargetBlock('RETURN'));
      body += A.INDENT + 'return ' + v(b, 'RETURN', O.NONE, type === 'String' ? '""' : type === 'bool' ? 'false' : '0') + ';\n';
    }
    A.definitions_['%' + name] = `${type} ${name}(${args.join(', ')}) {\n${body}}`;
    return null;
  }
  f.procedures_defnoreturn = procedure;
  f.procedures_defreturn = procedure;
  function callArgs(b) { return b.getVars().map((_, i) => v(b, 'ARG' + i, O.NONE, '0')).join(', '); }
  f.procedures_callnoreturn = (b) => st(`${A.getProcedureName(b.getFieldValue('NAME'))}(${callArgs(b)})`);
  f.procedures_callreturn = (b) => [`${A.getProcedureName(b.getFieldValue('NAME'))}(${callArgs(b)})`, O.CALL];
  f.procedures_ifreturn = function (b) {
    const val = b.hasReturnValue_ ? ' ' + v(b, 'VALUE', O.NONE, '0') : '';
    return `if (${v(b, 'CONDITION', O.NONE, 'false')}) {\n${A.INDENT}return${val};\n}\n`;
  };

  root.AltroBlocks.arduino = (ws) => A.workspaceToCode(ws);
  root.AltroBlocks.arduinoGenerator = A;
})(typeof window !== 'undefined' ? window : globalThis);
