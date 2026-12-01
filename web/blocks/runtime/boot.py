# Altrobyte brain block: start the Bluetooth link for the block editor, then main.py (the learner's program) runs.
try:
    import ab_ble
    print('Bluetooth name:', ab_ble.start())
except Exception as e:
    print('Bluetooth link not started:', e)
