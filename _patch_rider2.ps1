$ErrorActionPreference = 'Stop'
$path = 'E:\Flutter_project_folder\projects\basra_taksi\lib\views\rider\rider_trip_tracking_view.dart'
$utf8 = New-Object System.Text.UTF8Encoding($false)
$t = [IO.File]::ReadAllText($path, $utf8)
$t = $t -replace "`r`n", "`n"

# 1) driver listener + fallback
$start = $t.IndexOf('  void _listenToDriverLocation(String tripId) {')
$end = $t.IndexOf('  void _listenToRiderLocation() {')
if ($start -lt 0 -or $end -lt 0 -or $end -le $start) { throw 'driver block markers not found' }

$newDriver = @'
  void _listenToDriverLocation(String tripId) {
    _driverLocationSubscription?.cancel();
    _driverPollTimer?.cancel();

    // The backend relays driver fixes to the `trip:<id>` room as
    // `location_changed` (socket_master.js update_location). The rider must
    // JOIN that room and listen to that event; `driver_location_update` is
    // never emitted by the server, so the old listener never fired and the
    // marker only moved from the 5s REST fallback.
    final socket = SocketLocationService.to;
    final riderId = authController.currentUser.value?.id;
    if (riderId != null && riderId.isNotEmpty) {
      socket.joinTrip(tripId: tripId, userId: riderId, userType: 'rider');
    }

    _detachDriverSocketHandler();
    _driverSocketHandler = (data) {
      if (!mounted || _isDisposed || data is! Map) return;
      if (data['userType'] == 'rider') return;
      final lat = (data['lat'] as num?)?.toDouble();
      final lng = (data['lng'] as num?)?.toDouble();
      if (lat == null || lng == null) return;
      _applyDriverFix(LatLng(lat, lng), tripId,
          bearing: (data['bearing'] as num?)?.toDouble(), live: true);
    };
    socket.socket?.on('location_changed', _driverSocketHandler!);
    socket.socket?.on('driver_location_update', _driverSocketHandler!);

    // REST fallback only when the live socket has been silent.
    _driverPollTimer = Timer.periodic(const Duration(seconds: 5), (timer) {
      if (!mounted ||
          _isDisposed ||
          _lifecycleState == AppLifecycleState.paused) {
        timer.cancel();
        return;
      }
      final last = _lastLiveFixAt;
      if (last != null &&
          DateTime.now().difference(last) < const Duration(seconds: 15)) {
        return;
      }
      _fetchDriverLocationFallback(tripId);
    });
  }

  void _detachDriverSocketHandler() {
    final h = _driverSocketHandler;
    if (h == null) return;
    final s = SocketLocationService.to.socket;
    s?.off('location_changed', h);
    s?.off('driver_location_update', h);
    _driverSocketHandler = null;
  }

  void _applyDriverFix(LatLng pos, String tripId,
      {double? bearing, required bool live}) {
    if (live) _lastLiveFixAt = DateTime.now();

    final prev = _lastDriverFix;
    if (bearing != null) {
      _lastDriverBearing = bearing;
    } else if (prev != null &&
        const Distance().as(LengthUnit.Meter, prev, pos) >= 4) {
      _lastDriverBearing = _calculateBearing(prev, pos);
    }
    _lastDriverFix = pos;

    mapController.updateDriverMarker(
      location: pos,
      bearing: _lastDriverBearing,
      tripId: tripId,
    );

    if (tripController.activeTrip.value == null) return;
    final moved = _lastFitLocation == null
        ? double.infinity
        : const Distance().as(LengthUnit.Meter, _lastFitLocation!, pos);
    if (moved >= _fitThresholdMeters) {
      _lastFitLocation = pos;
      mapController.animatedMapMove(pos, 16.0, this);
    }
  }

  Future<void> _fetchDriverLocationFallback(String tripId) async {
    if (_isDisposed) return;

    try {
      final tripData = await UnifiedApiService.to.getTrip(tripId);
      if (tripData == null || tripData['trip'] == null || !mounted || _isDisposed) {
        return;
      }
      final driverLoc = tripData['trip']['driverLocation'];
      if (driverLoc != null && driverLoc['lat'] != null && driverLoc['lng'] != null) {
        _applyDriverFix(
          LatLng((driverLoc['lat'] as num).toDouble(),
              (driverLoc['lng'] as num).toDouble()),
          tripId,
          live: false,
        );
      }
    } catch (e) {
      logSwallowed('rider_trip_tracking_view._fetchDriverLocationFallback', e);
    }
  }

'@
$t = $t.Substring(0, $start) + $newDriver + $t.Substring($end)

# 2) rider location: drive from the live GPS tracker
$old = @'
    _riderLocationSubscription?.cancel();
    _pushRiderLocation(mapController.currentLocation.value);
    _riderLocationSubscription =
        mapController.currentLocation.listen((location) {
'@
$new = @'
    _riderLocationSubscription?.cancel();
    final tracker = UnifiedLocationTracker.to;
    if (!tracker.isTracking.value) tracker.startTracking();
    final first = tracker.currentLocation.value;
    if (first != null) mapController.updateRiderLocation(first);
    _pushRiderLocation(first ?? mapController.currentLocation.value);
    _riderLocationSubscription = tracker.currentLocation.listen((location) {
'@
$old = $old -replace "`r`n", "`n"; $new = $new -replace "`r`n", "`n"
if (-not $t.Contains($old)) { throw 'rider listener block not found' }
$t = $t.Replace($old, $new)

# 3) fields
$oldF = "  DateTime? _lastRiderPush;"
$newF = "  DateTime? _lastRiderPush;`n  Timer? _driverPollTimer;`n  void Function(dynamic)? _driverSocketHandler;`n  DateTime? _lastLiveFixAt;`n  LatLng? _lastDriverFix;`n  double _lastDriverBearing = 0.0;"
if (-not $t.Contains($oldF)) { throw 'field anchor not found' }
$t = $t.Replace($oldF, $newF)

# 4) cleanup
$oldC = "      SocketLocationService.to.socket?.off('driver_location_update');`n"
$newC = "      _driverPollTimer?.cancel();`n      _detachDriverSocketHandler();`n      if (trip != null) SocketLocationService.to.leaveTrip(trip.id);`n"
if (-not $t.Contains($oldC)) { throw 'cleanup anchor not found' }
$t = $t.Replace($oldC, $newC)

# 5) resume: restart live driver listening (regex, no non-ASCII anchors)
$rx = [regex]"(        _listenToTripUpdates\(trip\.id\);\n)(        logger\.i\('[^\n]*Polling resumed'\);)"
if (-not $rx.IsMatch($t)) { throw 'resume anchor not found' }
$t = $rx.Replace($t, '$1        _listenToDriverLocation(trip.id);' + "`n" + '$2', 1)

[IO.File]::WriteAllText($path, $t, $utf8)
'patched'
