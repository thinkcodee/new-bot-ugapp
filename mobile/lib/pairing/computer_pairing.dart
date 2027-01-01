part of 'computer_link.dart';

extension ComputerPairing on ComputerLink {
  Future<void> restore() async {
    if (_busy || _computer != null) return;
    _busy = true;
    _problem = null;
    try {
      final saved = await _transport.read();
      if (saved != null && !_disposed) _attach(saved);
    } on Exception {
      _problem = Problem.storage;
    } finally {
      _busy = false;
      if (_pairing != null) reconnect();
      _changed();
    }
  }

  bool get needsUnlock => _computer == null && _problem == Problem.storage;

  Future<Problem?> pair(Invitation invite) async {
    if (_busy || _acting || _disposed) return Problem.busy;
    if (needsUnlock) return Problem.storage;
    final local = _pairing;
    if (invite.isTailscale) {
      if (local == null || local.pin != invite.pin || !canReconnect) {
        return Problem.identity;
      }
      _stop();
    } else if (_computer != null || contains?.call(invite.pin) == true) {
      if (_computer == null) {
        _problem = Problem.duplicate;
        _changed();
      }
      return Problem.duplicate;
    }
    _busy = true;
    _problem = null;
    final digits = Random.secure().nextInt(1000000).toString().padLeft(6, '0');
    final pending = StreamIterator(
      _transport.pair(invite, digits, local: local),
    );
    _pending = pending;
    _code = digits;
    _changed();
    try {
      if (!await pending.moveNext()) return Problem.denied;
      final granted = Pairing(invite.host, invite.pin, pending.current);
      _pending = null;
      _changed();
      await pending.cancel();
      final Pairing saved;
      try {
        saved = local?.withTailscale(granted) ?? granted;
      } on FormatException {
        throw Problem.invalid;
      }
      try {
        await _transport.save(saved);
      } on Exception {
        try {
          await _transport.forget(granted);
        } on Problem {
          throw Problem.storage;
        }
        throw Problem.storage;
      }
      if (!_disposed) {
        _tailscaleRevoked = false;
        _attach(saved);
        if (local != null) {
          try {
            _clearRemoteGrant(saved.pin);
          } on Exception {
            return Problem.storage;
          }
        }
      }
      return null;
    } on Problem catch (error) {
      _problem = error;
      return error;
    } finally {
      _busy = false;
      _pending = null;
      _code = null;
      if (_pairing != null) reconnect();
      _changed();
    }
  }

  void _attach(Pairing pairing) {
    _pairing = pairing;
    if (pairing.tailscale != null) {
      final grant = store?.option('tailscale/${pairing.pin}');
      if (grant != null) _identities[true] = '${pairing.pin}/$grant';
    }
    _computer ??= Device.mac(pairing.pin)..name = store?.label(pairing.pin);
  }

  void _clearRemoteGrant(String pin) {
    _identities.remove(true);
    store?.clearTailscaleGrant(pin);
  }

  Future<void> _removeTailscale() async {
    final saved = _pairing;
    if (saved == null) return;
    _busy = true;
    _tailscaleRevoked = true;
    final local = Pairing(saved.host, saved.pin, saved.token);
    _pairing = local;
    _computer?.discardExcept(const []);
    try {
      await _transport.save(local);
      _clearRemoteGrant(saved.pin);
    } on Exception {
      _problem = Problem.storage;
      return;
    } finally {
      _busy = false;
      _changed();
    }
    reconnect();
  }

  Future<bool> _erase() async {
    _computer?.discardExcept(const []);
    try {
      if (_computer case final target?) store?.clearComputer(target.id);
      _identities.clear();
      await _transport.remove();
      return true;
    } on Exception {
      _problem = Problem.storage;
      _changed();
      return false;
    }
  }

  Future<bool> forget() async {
    if (_busy) return false;
    final saved = _active;
    final remote = _viaTailscale;
    final online = _online != null;
    _busy = true;
    _stop();
    _changed();
    var confirmed = _pairing == null;
    if (saved != null && online) {
      try {
        await _transport.forget(saved);
        confirmed = !remote;
      } on Problem catch (error) {
        confirmed = !remote && error == Problem.revoked;
      }
    }
    if (await _erase()) {
      _pairing = null;
      _viaTailscale = false;
      _tailscaleRevoked = false;
      _computer?.dispose();
      _computer = null;
      _problem = null;
    }
    _busy = false;
    _changed();
    return confirmed;
  }
}
