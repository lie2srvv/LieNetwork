package com.follow.clash.plugins

import android.app.DownloadManager
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

class StagedUpdateReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != DownloadManager.ACTION_DOWNLOAD_COMPLETE) return
        val id = intent.getLongExtra(DownloadManager.EXTRA_DOWNLOAD_ID, -1)
        if (id < 0 || id != StagedAppUpdate.activeId(context)) return
        val job = JobInfo.Builder(1044, ComponentName(context, StagedUpdateVerification::class.java))
            .setPersisted(true).setOverrideDeadline(0).build()
        context.getSystemService(JobScheduler::class.java).schedule(job)
    }
}

class StagedUpdateVerification : JobService() {
    private val worker = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    override fun onStartJob(params: JobParameters): Boolean {
        worker.launch {
            val result = runCatching { StagedAppUpdate.state(applicationContext) }
            jobFinished(params, result.isFailure)
        }
        return true
    }
    override fun onStopJob(params: JobParameters): Boolean = true
    override fun onDestroy() {
        worker.cancel()
        super.onDestroy()
    }
}
