package com.stevaris.app.core.designsystem.component

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.stevaris.app.core.common.CountryCode
import com.stevaris.app.core.designsystem.StevarisSpacing

/**
 * Country-picker + national-number pair feeding the mobile OTP send call --
 * shared by [com.stevaris.app.features.onboarding.IdentityVerificationScreen]
 * (mandatory post-signup verification) and
 * [com.stevaris.app.features.settings.UpdateMobileNumberScreen] (opt-in,
 * from Settings, mirroring `UpdateMobileNumberView.swift`'s reuse of the
 * same send/verify OTP pair on iOS). Previously private to the identity
 * verification screen; hoisted here once a second caller needed it.
 */
@Composable
fun CountryPhoneField(
    selectedCountry: CountryCode,
    phoneNumber: String,
    onCountrySelected: (CountryCode) -> Unit,
    onPhoneNumberChange: (String) -> Unit,
) {
    var menuExpanded by remember { mutableStateOf(false) }
    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
        Column {
            OutlinedTextField(
                value = selectedCountry.displayLabel,
                onValueChange = {},
                readOnly = true,
                label = { Text("Country") },
                modifier = Modifier
                    .width(140.dp)
                    .clickable { menuExpanded = true },
            )
            DropdownMenu(expanded = menuExpanded, onDismissRequest = { menuExpanded = false }) {
                CountryCode.all.forEach { country ->
                    DropdownMenuItem(
                        text = { Text(country.displayLabel + " " + country.name) },
                        onClick = {
                            onCountrySelected(country)
                            menuExpanded = false
                        },
                    )
                }
            }
        }
        Spacer(Modifier.width(StevarisSpacing.sm))
        OutlinedTextField(
            value = phoneNumber,
            onValueChange = onPhoneNumberChange,
            label = { Text("Mobile number") },
            singleLine = true,
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Phone),
            modifier = Modifier.fillMaxWidth(),
        )
    }
}
