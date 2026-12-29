package app.harbor.phone.downloads

import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Build
import android.os.IBinder
import androidx.annotation.RequiresApi
import app.harbor.core.base.tr
import app.harbor.core.downloads.DownloadItem
import app.harbor.core.downloads.DownloadProgress
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

private const val NOTICE = 4201
private const val JOB = 4201
private const val CHANNEL = "downloads"
private const val PAUSE = "app.harbor.phone.downloads.PAUSE"
private const val CANCEL = "app.harbor.phone.downloads.CANCEL"

/** A user-started data transfer job from Android 14, a foreground service of type dataSync before it. */
object DownloadRunner {
    fun start(context: Context, downloads: PhoneDownloads) {
        if (!downloads.busy) return
        // Refused while the app is in the background; the fetch goes on as long as the process does.
        runCatching {
            if (Build.VERSION.SDK_INT >= 34) schedule(context, downloads)
            else context.startForegroundService(Intent(context, DownloadService::class.java))
        }
    }

    /** Whether it may use mobile data is part of what the job asks for. */
    fun restart(context: Context, downloads: PhoneDownloads) {
        if (Build.VERSION.SDK_INT >= 34) context.getSystemService(JobScheduler::class.java)?.cancel(JOB)
        start(context, downloads)
    }

    @RequiresApi(34)
    private fun schedule(context: Context, downloads: PhoneDownloads) {
        val jobs = context.getSystemService(JobScheduler::class.java) ?: return
        if (jobs.getPendingJob(JOB) != null) return
        val network = NetworkRequest.Builder().addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
        if (!downloads.usesMobileData) network.addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
        jobs.schedule(
            JobInfo.Builder(JOB, ComponentName(context, DownloadJob::class.java))
                .setUserInitiated(true)
                .setRequiredNetwork(network.build())
                .setEstimatedNetworkBytes(JobInfo.NETWORK_BYTES_UNKNOWN.toLong(), JobInfo.NETWORK_BYTES_UNKNOWN.toLong())
                // Comes back after a restart of the phone; it is only there while something waits.
                .setPersisted(true)
                .build(),
        )
    }
}

/** How far all of it is, with pause and cancel. */
object DownloadNotice {
    private var shownAt = 0L

    private fun manager(context: Context): NotificationManager {
        val manager = context.getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(NotificationChannel(CHANNEL, tr("Downloads"), NotificationManager.IMPORTANCE_LOW))
        return manager
    }

    fun of(context: Context, downloads: PhoneDownloads): Notification {
        manager(context)
        val items = downloads.center.items().filter { it.status == DownloadItem.Status.downloading }
        val ratio = DownloadProgress.of(items)?.ratio
        fun act(action: String) = PendingIntent.getBroadcast(
            context, 0, Intent(context, DownloadActions::class.java).setAction(action), PendingIntent.FLAG_IMMUTABLE,
        )
        val open = context.packageManager.getLaunchIntentForPackage(context.packageName)
        return Notification.Builder(context, CHANNEL)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle(tr("Downloading"))
            .setContentText(items.singleOrNull()?.name ?: items.size.toString())
            .setProgress(100, ((ratio ?: 0.0) * 100).toInt(), ratio == null)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(open?.let { PendingIntent.getActivity(context, 0, it, PendingIntent.FLAG_IMMUTABLE) })
            .addAction(Notification.Action.Builder(null, tr("Pause"), act(PAUSE)).build())
            .addAction(Notification.Action.Builder(null, tr("Cancel"), act(CANCEL)).build())
            .build()
    }

    /** At most once a second: Android drops notifications that come faster. */
    @SuppressLint("MissingPermission", "NotificationPermission")
    fun update(context: Context) {
        val now = System.currentTimeMillis()
        if (!running || now - shownAt < 1000) return
        shownAt = now
        manager(context).notify(NOTICE, of(context, PhoneDownloads.get(context)))
    }

    /** A job or the service shows it now. */
    var running = false
}

/** Waits until nothing is left to fetch. */
private suspend fun untilDone(downloads: PhoneDownloads) {
    downloads.goOn()
    while (downloads.busy) delay(1000)
}

@SuppressLint("SpecifyJobSchedulerIdRange")
class DownloadJob : JobService() {
    private var watching: Job? = null

    override fun onStartJob(params: JobParameters): Boolean {
        if (Build.VERSION.SDK_INT < 34) return false
        val downloads = PhoneDownloads.get(this)
        setNotification(params, NOTICE, DownloadNotice.of(this, downloads), JOB_END_NOTIFICATION_POLICY_REMOVE)
        DownloadNotice.running = true
        watching = downloads.scope.launch {
            untilDone(downloads)
            DownloadNotice.running = false
            jobFinished(params, false)
        }
        return true
    }

    /** The network left, or the system wants the room: asked for again, and each goes on from its part. */
    override fun onStopJob(params: JobParameters): Boolean {
        watching?.cancel()
        DownloadNotice.running = false
        return PhoneDownloads.get(this).busy
    }
}

class DownloadService : Service() {
    private var watching: Job? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val downloads = PhoneDownloads.get(this)
        val notice = DownloadNotice.of(this, downloads)
        if (Build.VERSION.SDK_INT >= 29) startForeground(NOTICE, notice, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC) else startForeground(NOTICE, notice)
        DownloadNotice.running = true
        if (watching?.isActive != true) watching = downloads.scope.launch {
            untilDone(downloads)
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
        }
        return START_STICKY
    }

    override fun onDestroy() {
        watching?.cancel()
        DownloadNotice.running = false
    }
}

class DownloadActions : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val center = PhoneDownloads.get(context).center
        for (d in center.items()) when (intent.action) {
            PAUSE -> center.pause(d.id)
            CANCEL -> center.cancel(d.id)
        }
    }
}

/** Before Android 14 the service is started again after a restart, if something waits; later the job comes back itself. */
class DownloadBoot : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED || Build.VERSION.SDK_INT >= 34) return
        PhoneDownloads.get(context).wake()
    }
}
