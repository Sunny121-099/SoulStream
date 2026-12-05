package com.soulstream.app

import android.app.Activity
import android.content.Intent
import android.os.Bundle

/** Reopens the existing Flutter screen without forwarding data from the browser. */
class SpotifyReturnActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val returnLink = intent.data
        if (intent.action == Intent.ACTION_VIEW &&
            returnLink != null &&
            returnLink.scheme == "soulstream" &&
            returnLink.host == "spotify-return"
        ) {
            startActivity(
                Intent(this, MainActivity::class.java).addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP
                )
            )
        }
        finish()
    }
}
