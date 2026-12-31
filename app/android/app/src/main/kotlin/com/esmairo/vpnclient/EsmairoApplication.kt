package com.esmairo.vpnclient

import org.strongswan.android.logic.StrongSwanApplication

/** Initializes strongSwan's profile database and certificate provider while
 * keeping Flutter's MainActivity as the only launcher. */
class EsmairoApplication : StrongSwanApplication()
