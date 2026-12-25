import Testing

/// Every suite that opens the camera is nested in here, so they take turns. There is one camera: a second session
/// starting takes it from the first, which then gets no photo, or one the camera exposed by itself. `.serialized` on
/// a suite only orders its own tests; on a parent it orders the suites inside it too.
@Suite("Camera", .serialized)
enum CameraTests {}
