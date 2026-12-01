// Altrobyte Blocks: the blocks, the MicroPython they write, the toolbox and the ready-made projects (28 Nov 2026,
// founder: "block base coding platform" for the plug-and-play blocks in schools). Every block here is one function in
// runtime/altrobyte.py; the colours match the 3D-printed blocks (input blue, output orange, motion green).
// Loaded by index.html in the browser and by tools/blocks_check.js in Node, so it touches only Blockly and python.
(function (root) {
  const Blockly = root.Blockly;
  const py = root.python;
  const G = py.pythonGenerator;
  const O = py.Order;

  const C = { brain: '#475569', input: '#2F7CF6', output: '#F2711C', motion: '#1FA855', car: '#0EA5A5', altron: '#9B5DE5' };
  const PORTS = [['P1', '1'], ['P2', '2'], ['P3', '3'], ['P4', '4'], ['P5', '5']];
  const ON_OFF = [['on', 'on'], ['off', 'off']];
  const port = (def) => ({ type: 'field_dropdown', name: 'PORT', options: PORTS.slice().sort((a, b) => (a[1] === def ? -1 : b[1] === def ? 1 : 0)) });
  const num = (name) => ({ type: 'input_value', name, check: 'Number' });

  const defs = [
    // brain
    { type: 'ab_start', message0: '▶ when Run is pressed %1 %2', args0: [{ type: 'input_dummy' }, { type: 'input_statement', name: 'DO' }],
      colour: C.brain, tooltip: 'Your program starts here. Blocks that are not inside this do not run.' },
    { type: 'ab_forever', message0: 'repeat forever %1 %2', args0: [{ type: 'input_dummy' }, { type: 'input_statement', name: 'DO' }],
      previousStatement: null, colour: C.brain, tooltip: 'Runs the blocks inside again and again, until you press Stop.' },
    { type: 'ab_wait', message0: 'wait %1 seconds', args0: [num('SECONDS')], inputsInline: true, previousStatement: null, nextStatement: null, colour: C.brain },
    { type: 'ab_print', message0: 'show in Output %1', args0: [{ type: 'input_value', name: 'TEXT' }], previousStatement: null, nextStatement: null,
      colour: C.brain, tooltip: 'Shows a value in the Output panel of this page.' },
    { type: 'ab_seconds', message0: 'seconds since Run', output: 'Number', colour: C.brain },
    // input
    { type: 'ab_button', message0: 'button on %1 is pressed', args0: [port('5')], output: 'Boolean', colour: C.input },
    { type: 'ab_knob', message0: 'knob on %1 (0-100)', args0: [port('2')], output: 'Number', colour: C.input, tooltip: 'Plug into P1 or P2.' },
    { type: 'ab_light', message0: 'light level on %1 (0-100)', args0: [port('2')], output: 'Number', colour: C.input, tooltip: 'Plug into P1 or P2.' },
    { type: 'ab_soil', message0: 'soil wetness on %1 (0-100)', args0: [port('1')], output: 'Number', colour: C.input, tooltip: 'Plug into P1 or P2.' },
    { type: 'ab_motion', message0: 'motion seen on %1', args0: [port('5')], output: 'Boolean', colour: C.input },
    { type: 'ab_distance', message0: 'distance in cm on %1', args0: [port('4')], output: 'Number', colour: C.input, tooltip: 'Not on P2: the distance block also sends a pulse.' },
    { type: 'ab_temperature', message0: 'temperature °C on %1', args0: [port('5')], output: 'Number', colour: C.input },
    { type: 'ab_humidity', message0: 'humidity %% on %1', args0: [port('5')], output: 'Number', colour: C.input },
    { type: 'ab_line', message0: 'line sensor on %1 %2 sees black', args0: [port('5'), { type: 'field_dropdown', name: 'SIDE', options: [['left', 'left'], ['right', 'right']] }], output: 'Boolean', colour: C.input },
    // output
    { type: 'ab_led', message0: 'LED on %1 %2', args0: [port('3'), { type: 'field_dropdown', name: 'STATE', options: ON_OFF }], previousStatement: null, nextStatement: null, colour: C.output },
    { type: 'ab_rgb', message0: 'colour light on %1 %2', args0: [port('3'), { type: 'field_dropdown', name: 'COLOUR', options: [['red', 'red'], ['green', 'green'], ['blue', 'blue'], ['yellow', 'yellow'], ['white', 'white'], ['purple', 'purple'], ['orange', 'orange'], ['off', 'off']] }], previousStatement: null, nextStatement: null, colour: C.output },
    { type: 'ab_traffic', message0: 'traffic light on %1 show %2', args0: [port('3'), { type: 'field_dropdown', name: 'SHOW', options: [['red', 'red'], ['yellow', 'yellow'], ['green', 'green'], ['nothing', 'off']] }], previousStatement: null, nextStatement: null, colour: C.output },
    { type: 'ab_buzzer', message0: 'buzzer on %1 %2', args0: [port('4'), { type: 'field_dropdown', name: 'STATE', options: ON_OFF }], previousStatement: null, nextStatement: null, colour: C.output },
    { type: 'ab_beep', message0: 'beep on %1 %2 tone for %3 seconds', args0: [port('4'), { type: 'field_dropdown', name: 'TONE', options: [['middle', 'mid'], ['low', 'low'], ['high', 'high']] }, num('SECONDS')], inputsInline: true, previousStatement: null, nextStatement: null, colour: C.output },
    { type: 'ab_relay', message0: 'relay on %1 %2', args0: [port('3'), { type: 'field_dropdown', name: 'STATE', options: ON_OFF }], previousStatement: null, nextStatement: null, colour: C.output, tooltip: 'Only 5 V or 12 V things: never mains (230 V).' },
    { type: 'ab_screen', message0: 'screen line %1 write %2', args0: [{ type: 'field_dropdown', name: 'LINE', options: [['1', '1'], ['2', '2'], ['3', '3'], ['4', '4']] }, { type: 'input_value', name: 'TEXT' }], inputsInline: true, previousStatement: null, nextStatement: null, colour: C.output, tooltip: 'The screen plugs into P6.' },
    { type: 'ab_screen_clear', message0: 'clear the screen', previousStatement: null, nextStatement: null, colour: C.output },
    // motion
    { type: 'ab_servo', message0: 'servo on %1 turn to %2 degrees', args0: [port('3'), num('ANGLE')], inputsInline: true, previousStatement: null, nextStatement: null, colour: C.motion },
    { type: 'ab_motor', message0: 'motor on %1 speed %2', args0: [port('3'), num('SPEED')], inputsInline: true, previousStatement: null, nextStatement: null, colour: C.motion, tooltip: '-100 is full backwards, 0 stops, 100 is full forwards.' },
    { type: 'ab_motor_stop', message0: 'stop motor on %1', args0: [port('3')], previousStatement: null, nextStatement: null, colour: C.motion },
    // robot car
    { type: 'ab_car_setup', message0: 'robot car with %1 wheels: left %2 right %3', args0: [{ type: 'field_dropdown', name: 'KIND', options: [['servo', 'servo'], ['motor', 'motor']] }, { type: 'field_dropdown', name: 'LEFT', options: PORTS }, { type: 'field_dropdown', name: 'RIGHT', options: PORTS.slice(1).concat([PORTS[0]]) }], previousStatement: null, nextStatement: null, colour: C.car },
    { type: 'ab_car', message0: 'car go %1 at speed %2', args0: [{ type: 'field_dropdown', name: 'DIR', options: [['forward', 'forward'], ['backward', 'backward'], ['left', 'left'], ['right', 'right']] }, num('SPEED')], inputsInline: true, previousStatement: null, nextStatement: null, colour: C.car },
    { type: 'ab_car_for', message0: 'car go %1 for %2 seconds', args0: [{ type: 'field_dropdown', name: 'DIR', options: [['forward', 'forward'], ['backward', 'backward'], ['left', 'left'], ['right', 'right']] }, num('SECONDS')], inputsInline: true, previousStatement: null, nextStatement: null, colour: C.car },
    { type: 'ab_car_stop', message0: 'car stop', previousStatement: null, nextStatement: null, colour: C.car },
    // Altron
    { type: 'ab_altron', message0: 'Altron %1', args0: [{ type: 'field_dropdown', name: 'MOVE', options: [['wave hello', 'wave'], ['namaste', 'namaste'], ['dance', 'dance'], ['look left', 'look_left'], ['look right', 'look_right'], ['stand straight', 'home']] }], previousStatement: null, nextStatement: null, colour: C.altron, tooltip: 'Altron plugs into P6.' },
    { type: 'ab_altron_joint', message0: 'Altron move %1 to %2 degrees', args0: [{ type: 'field_dropdown', name: 'JOINT', options: [['head', 'head'], ['left arm', 'left_arm'], ['left elbow', 'left_elbow'], ['right arm', 'right_arm'], ['right elbow', 'right_elbow'], ['left leg', 'left_leg'], ['right leg', 'right_leg']] }, num('ANGLE')], inputsInline: true, previousStatement: null, nextStatement: null, colour: C.altron },
  ];
  Blockly.common.defineBlocks(Blockly.common.createBlockDefinitionsFromJsonArray(defs));

  // ---- MicroPython ----
  const use = (g) => { g.definitions_['import_ab'] = 'import altrobyte as ab'; };
  const P = (b) => b.getFieldValue('PORT');
  const v = (b, g, name, dflt) => g.valueToCode(b, name, O.NONE) || dflt;
  const stmt = (fn) => (b, g) => { use(g); return fn(b, g) + '\n'; };
  const val = (fn) => (b, g) => { use(g); return [fn(b, g), O.FUNCTION_CALL]; };
  const bool = (s) => (s === 'on' ? 'True' : 'False');
  const f = G.forBlock;

  f.ab_start = (b, g) => { use(g); const first = b.getInputTargetBlock('DO'); return first ? g.blockToCode(first) : ''; };
  f.ab_forever = (b, g) => { use(g); return 'while True:\n' + (g.statementToCode(b, 'DO') || '') + g.INDENT + 'ab.tick()\n'; };
  f.ab_wait = stmt((b, g) => `ab.wait(${v(b, g, 'SECONDS', '1')})`);
  f.ab_print = stmt((b, g) => `ab.log(${v(b, g, 'TEXT', "''")})`);
  f.ab_seconds = val(() => 'ab.seconds()');
  f.ab_button = val((b) => `ab.button(${P(b)})`);
  f.ab_knob = val((b) => `ab.knob(${P(b)})`);
  f.ab_light = val((b) => `ab.light(${P(b)})`);
  f.ab_soil = val((b) => `ab.soil(${P(b)})`);
  f.ab_motion = val((b) => `ab.motion(${P(b)})`);
  f.ab_distance = val((b) => `ab.distance(${P(b)})`);
  f.ab_temperature = val((b) => `ab.temperature(${P(b)})`);
  f.ab_humidity = val((b) => `ab.humidity(${P(b)})`);
  f.ab_line = val((b) => `ab.line(${P(b)}, '${b.getFieldValue('SIDE')}')`);
  f.ab_led = stmt((b) => `ab.led(${P(b)}, ${bool(b.getFieldValue('STATE'))})`);
  f.ab_rgb = stmt((b) => `ab.rgb(${P(b)}, '${b.getFieldValue('COLOUR')}')`);
  f.ab_traffic = stmt((b) => `ab.traffic(${P(b)}, '${b.getFieldValue('SHOW')}')`);
  f.ab_buzzer = stmt((b) => `ab.buzzer(${P(b)}, ${bool(b.getFieldValue('STATE'))})`);
  f.ab_beep = stmt((b, g) => `ab.beep(${P(b)}, ${v(b, g, 'SECONDS', '0.2')}, '${b.getFieldValue('TONE')}')`);
  f.ab_relay = stmt((b) => `ab.relay(${P(b)}, ${bool(b.getFieldValue('STATE'))})`);
  f.ab_screen = stmt((b, g) => `ab.screen(${v(b, g, 'TEXT', "''")}, ${b.getFieldValue('LINE')})`);
  f.ab_screen_clear = stmt(() => 'ab.screen_clear()');
  f.ab_servo = stmt((b, g) => `ab.servo(${P(b)}, ${v(b, g, 'ANGLE', '90')})`);
  f.ab_motor = stmt((b, g) => `ab.motor(${P(b)}, ${v(b, g, 'SPEED', '0')})`);
  f.ab_motor_stop = stmt((b) => `ab.motor(${P(b)}, 0)`);
  f.ab_car_setup = stmt((b) => `ab.car_setup('${b.getFieldValue('KIND')}', ${b.getFieldValue('LEFT')}, ${b.getFieldValue('RIGHT')})`);
  f.ab_car = stmt((b, g) => `ab.car('${b.getFieldValue('DIR')}', ${v(b, g, 'SPEED', '60')})`);
  f.ab_car_for = stmt((b, g) => `ab.car('${b.getFieldValue('DIR')}')\nab.wait(${v(b, g, 'SECONDS', '1')})\nab.car_stop()`);
  f.ab_car_stop = stmt(() => 'ab.car_stop()');
  f.ab_altron = stmt((b) => `ab.altron('${b.getFieldValue('MOVE')}')`);
  f.ab_altron_joint = stmt((b, g) => `ab.altron_joint('${b.getFieldValue('JOINT')}', ${v(b, g, 'ANGLE', '90')})`);

  // The code a learner reads, and the main.py the board runs: the same program, kept safe (all outputs off and a
  // plain message on a mistake) and with a breath in every loop so Stop and Bluetooth keep working.
  function code(ws, forBoard) {
    G.INFINITE_LOOP_TRAP = forBoard ? 'ab.tick()\n' : null;
    let src = G.workspaceToCode(ws);
    G.INFINITE_LOOP_TRAP = null;
    if (!src.trim()) src = 'import altrobyte as ab\n';
    if (!forBoard) return src;
    const body = src.split('\n').map((l) => (l ? '    ' + l : l)).join('\n');
    return '# Made with Altrobyte Blocks\ntry:\n' + body + '\n    pass\nexcept Exception as e:\n    import altrobyte\n    altrobyte.fail(e)\n';
  }

  // ---- toolbox ----
  const n = (x) => ({ shadow: { type: 'math_number', fields: { NUM: x } } });
  const t = (x) => ({ shadow: { type: 'text', fields: { TEXT: x } } });
  const blk = (type, inputs) => (inputs ? { kind: 'block', type, inputs } : { kind: 'block', type });
  const toolbox = {
    kind: 'categoryToolbox',
    contents: [
      { kind: 'category', name: 'Start', colour: C.brain, contents: [blk('ab_start'), blk('ab_forever'), blk('ab_wait', { SECONDS: n(1) }), blk('ab_print', { TEXT: t('Hello') }), blk('ab_seconds')] },
      { kind: 'category', name: 'Sensors', colour: C.input, contents: ['ab_button', 'ab_distance', 'ab_light', 'ab_temperature', 'ab_humidity', 'ab_motion', 'ab_soil', 'ab_knob', 'ab_line'].map((x) => blk(x)) },
      { kind: 'category', name: 'Lights & sound', colour: C.output, contents: [blk('ab_led'), blk('ab_rgb'), blk('ab_traffic'), blk('ab_buzzer'), blk('ab_beep', { SECONDS: n(0.2) }), blk('ab_screen', { TEXT: t('Hello') }), blk('ab_screen_clear'), blk('ab_relay')] },
      { kind: 'category', name: 'Motion', colour: C.motion, contents: [blk('ab_servo', { ANGLE: n(90) }), blk('ab_motor', { SPEED: n(60) }), blk('ab_motor_stop')] },
      { kind: 'category', name: 'Robot car', colour: C.car, contents: [blk('ab_car_setup'), blk('ab_car', { SPEED: n(60) }), blk('ab_car_for', { SECONDS: n(1) }), blk('ab_car_stop')] },
      { kind: 'category', name: 'Altron', colour: C.altron, contents: [blk('ab_altron'), blk('ab_altron_joint', { ANGLE: n(90) })] },
      { kind: 'sep' },
      { kind: 'category', name: 'Logic', categorystyle: 'logic_category', contents: [blk('controls_if'), { kind: 'block', type: 'controls_if', extraState: { hasElse: true } }, blk('logic_compare', { A: n(0), B: n(20) }), blk('logic_operation'), blk('logic_negate'), blk('logic_boolean')] },
      { kind: 'category', name: 'Loops', categorystyle: 'loop_category', contents: [blk('controls_repeat_ext', { TIMES: n(5) }), blk('controls_whileUntil'), blk('controls_for', { FROM: n(1), TO: n(10), BY: n(1) }), blk('controls_flow_statements')] },
      { kind: 'category', name: 'Maths', categorystyle: 'math_category', contents: [blk('math_number'), blk('math_arithmetic', { A: n(1), B: n(1) }), blk('math_random_int', { FROM: n(1), TO: n(100) }), blk('math_round', { NUM: n(3.1) }), blk('math_modulo', { DIVIDEND: n(64), DIVISOR: n(10) }), blk('math_constrain', { VALUE: n(50), LOW: n(0), HIGH: n(100) })] },
      { kind: 'category', name: 'Text', categorystyle: 'text_category', contents: [blk('text'), blk('text_join')] },
      { kind: 'category', name: 'Variables', categorystyle: 'variable_category', custom: 'VARIABLE' },
      { kind: 'category', name: 'My blocks', categorystyle: 'procedure_category', custom: 'PROCEDURE' },
    ],
  };

  // ---- ready-made projects ----
  const B = (type, extra) => Object.assign({ type }, extra || {});
  const chain = (...bs) => { for (let i = bs.length - 2; i >= 0; i--) bs[i].next = { block: bs[i + 1] }; return { block: bs[0] }; };
  const N = (x) => ({ shadow: { type: 'math_number', fields: { NUM: x } } });
  const T = (x) => ({ shadow: { type: 'text', fields: { TEXT: x } } });
  const wait = (s) => B('ab_wait', { inputs: { SECONDS: N(s) } });
  const forever = (...bs) => B('ab_forever', { inputs: { DO: chain(...bs) } });
  const start = (...bs) => ({ blocks: { languageVersion: 0, blocks: [B('ab_start', { x: 30, y: 30, inputs: { DO: chain(...bs) } })] } });
  const ifElse = (cond, yes, no) => B('controls_if', { extraState: no ? { hasElse: true } : undefined, inputs: Object.assign({ IF0: { block: cond }, DO0: chain(...yes) }, no ? { ELSE: chain(...no) } : {}) });
  const cmp = (op, a, bnum) => B('logic_compare', { fields: { OP: op }, inputs: { A: { block: a }, B: N(bnum) } });
  const join = (text, valueBlock) => B('text_join', { extraState: { itemCount: 2 }, inputs: { ADD0: T(text), ADD1: { block: valueBlock } } });

  const examples = [
    { id: 'blink', grade: 'Class 9', title: 'Blink an LED', parts: 'LED on P3',
      state: start(forever(B('ab_led', { fields: { PORT: '3', STATE: 'on' } }), wait(0.5), B('ab_led', { fields: { PORT: '3', STATE: 'off' } }), wait(0.5))) },
    { id: 'traffic', grade: 'Class 9', title: 'Traffic light', parts: 'Traffic light on P3',
      state: start(forever(B('ab_traffic', { fields: { PORT: '3', SHOW: 'red' } }), wait(3), B('ab_traffic', { fields: { PORT: '3', SHOW: 'yellow' } }), wait(1), B('ab_traffic', { fields: { PORT: '3', SHOW: 'green' } }), wait(3), B('ab_traffic', { fields: { PORT: '3', SHOW: 'yellow' } }), wait(1))) },
    { id: 'night-lamp', grade: 'Class 9', title: 'Automatic night lamp', parts: 'Light sensor on P2, colour light on P3',
      state: start(forever(ifElse(cmp('LT', B('ab_light', { fields: { PORT: '2' } }), 30), [B('ab_rgb', { fields: { PORT: '3', COLOUR: 'white' } })], [B('ab_rgb', { fields: { PORT: '3', COLOUR: 'off' } })]), wait(0.2))) },
    { id: 'parking', grade: 'Class 10', title: 'Parking alert', parts: 'Distance on P4, buzzer on P5',
      state: start(forever(ifElse(cmp('LT', B('ab_distance', { fields: { PORT: '4' } }), 20), [B('ab_beep', { fields: { PORT: '5', TONE: 'high' }, inputs: { SECONDS: N(0.1) } }), wait(0.1)], [B('ab_buzzer', { fields: { PORT: '5', STATE: 'off' } })]))) },
    { id: 'dustbin', grade: 'Class 10', title: 'Smart dustbin', parts: 'Distance on P4, servo on P3',
      state: start(forever(ifElse(cmp('LT', B('ab_distance', { fields: { PORT: '4' } }), 15), [B('ab_servo', { fields: { PORT: '3' }, inputs: { ANGLE: N(90) } }), wait(3)], [B('ab_servo', { fields: { PORT: '3' }, inputs: { ANGLE: N(0) } })]), wait(0.2))) },
    { id: 'weather', grade: 'Class 10', title: 'Weather station', parts: 'Temperature on P5, screen on P6',
      state: start(forever(B('ab_screen', { fields: { LINE: '1' }, inputs: { TEXT: { block: join('Temp C: ', B('ab_temperature', { fields: { PORT: '5' } })) } } }), B('ab_screen', { fields: { LINE: '2' }, inputs: { TEXT: { block: join('Humidity: ', B('ab_humidity', { fields: { PORT: '5' } })) } } }), wait(2))) },
    { id: 'car', grade: 'Class 11', title: 'Robot car that avoids walls', parts: 'Servo wheels on P3 and P4, distance on P5',
      state: start(B('ab_car_setup', { fields: { KIND: 'servo', LEFT: '3', RIGHT: '4' } }), forever(ifElse(cmp('LT', B('ab_distance', { fields: { PORT: '5' } }), 20), [B('ab_car_for', { fields: { DIR: 'backward' }, inputs: { SECONDS: N(0.5) } }), B('ab_car_for', { fields: { DIR: 'right' }, inputs: { SECONDS: N(0.4) } })], [B('ab_car', { fields: { DIR: 'forward' }, inputs: { SPEED: N(60) } })]), wait(0.05))) },
    { id: 'altron', grade: 'Class 9-12', title: 'Altron says hello', parts: 'Altron on P6',
      state: start(B('ab_altron', { fields: { MOVE: 'wave' } }), wait(1), B('ab_altron', { fields: { MOVE: 'namaste' } }), B('ab_print', { inputs: { TEXT: T('Namaste from Altron!') } }), B('ab_altron', { fields: { MOVE: 'home' } })) },
  ];

  root.AltroBlocks = { code, toolbox, examples, colours: C };
})(typeof window !== 'undefined' ? window : globalThis);
