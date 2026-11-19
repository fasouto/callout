import CalloutUI
import CalloutUpdates

// A development build would offer its own build number as out of date.
#if DEBUG
CalloutApplication.run()
#else
CalloutApplication.run(updater: SparkleUpdater())
#endif
