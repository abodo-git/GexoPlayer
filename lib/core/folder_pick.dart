/// The path of the folder a picker handed back, or null when there is nothing
/// we can walk.
///
/// FilePicker.pickDirectory returns a Uri. On desktop that is `file://` and it
/// converts to a path; on Android it can be `content://`, which has no
/// filesystem path at all - `toFilePath` throws UnsupportedError for every
/// scheme that is not `file`, which is the check this makes instead of testing
/// the scheme by hand. Returning null keeps the decision here and leaves the
/// caller in charge of what to say to the person.
String? folderPathOf(Uri? picked) {
  if (picked == null) return null;
  try {
    return picked.toFilePath();
  } on UnsupportedError {
    return null;
  }
}
