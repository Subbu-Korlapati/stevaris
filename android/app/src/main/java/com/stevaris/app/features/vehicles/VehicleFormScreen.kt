package com.stevaris.app.features.vehicles

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExposedDropdownMenuBox
import androidx.compose.material3.ExposedDropdownMenuDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.MenuAnchorType
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.stevaris.app.core.designsystem.StevarisSpacing
import com.stevaris.app.core.designsystem.component.PrimaryButton

private val connectorTypes = listOf("Type1", "Type2")
private val portLocations = listOf(
    "front_left", "front_right", "rear_left", "rear_right", "rear_center", "other",
)

@Composable
fun VehicleFormScreen(
    onBack: () -> Unit,
    viewModel: VehicleFormViewModel = hiltViewModel(),
) {
    val uiState by viewModel.uiState.collectAsStateWithLifecycle()

    LaunchedEffect(uiState.saved) {
        if (uiState.saved) onBack()
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(if (uiState.isEditing) "Edit vehicle" else "Add vehicle") },
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Back")
                    }
                },
            )
        },
    ) { padding ->
        Column(
            Modifier
                .fillMaxSize()
                .padding(padding)
                .padding(StevarisSpacing.lg)
                .verticalScroll(rememberScrollState()),
        ) {
            SectionLabel("About your vehicle")
            OutlinedTextField(
                value = uiState.nickname,
                onValueChange = { value -> viewModel.update { it.copy(nickname = value) } },
                label = { Text("Nickname (optional)") },
                modifier = Modifier.fillMaxWidth(),
                singleLine = true,
            )
            Spacer(Modifier.height(StevarisSpacing.sm))
            OutlinedTextField(
                value = uiState.make,
                onValueChange = { value -> viewModel.update { it.copy(make = value) } },
                label = { Text("Make (optional)") },
                modifier = Modifier.fillMaxWidth(),
                singleLine = true,
            )
            Spacer(Modifier.height(StevarisSpacing.sm))
            OutlinedTextField(
                value = uiState.model,
                onValueChange = { value -> viewModel.update { it.copy(model = value) } },
                label = { Text("Model (optional)") },
                modifier = Modifier.fillMaxWidth(),
                singleLine = true,
            )
            Spacer(Modifier.height(StevarisSpacing.sm))
            OutlinedTextField(
                value = uiState.modelYear,
                onValueChange = { value -> viewModel.update { it.copy(modelYear = value.filter { ch -> ch.isDigit() }.take(4)) } },
                label = { Text("Model year (optional)") },
                modifier = Modifier.fillMaxWidth(),
                singleLine = true,
            )
            Spacer(Modifier.height(StevarisSpacing.lg))
            SectionLabel("Charging")
            ChoiceField(
                label = "Connector type",
                value = uiState.connectorType,
                options = connectorTypes,
                onSelect = { value -> viewModel.update { it.copy(connectorType = value) } },
            )
            Spacer(Modifier.height(StevarisSpacing.sm))
            OutlinedTextField(
                value = uiState.maxAcKw,
                onValueChange = { value -> viewModel.update { it.copy(maxAcKw = value) } },
                label = { Text("Onboard AC limit, kW (optional)") },
                modifier = Modifier.fillMaxWidth(),
                singleLine = true,
            )
            Spacer(Modifier.height(StevarisSpacing.sm))
            ChoiceField(
                label = "Charge port location (optional)",
                value = uiState.chargePortLocation ?: "Not set",
                options = listOf("Not set") + portLocations,
                onSelect = { value ->
                    viewModel.update { it.copy(chargePortLocation = value.takeIf { choice -> choice != "Not set" }) }
                },
            )
            Text(
                "AC launch scope only supports Type 1 and Type 2 connectors.",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(top = StevarisSpacing.xs),
            )
            Spacer(Modifier.height(StevarisSpacing.md))
            Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                Text("Default vehicle", modifier = Modifier.weight(1f))
                Switch(
                    checked = uiState.isDefault,
                    onCheckedChange = { checked -> viewModel.update { it.copy(isDefault = checked) } },
                )
            }
            Text(
                "Used to flag connector mismatches on station detail. You can still charge with any vehicle.",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            uiState.errorMessage?.let {
                Spacer(Modifier.height(StevarisSpacing.sm))
                Text(it, color = MaterialTheme.colorScheme.error)
            }
            Spacer(Modifier.height(StevarisSpacing.lg))
            PrimaryButton(
                text = if (uiState.isEditing) "Save changes" else "Add vehicle",
                onClick = viewModel::save,
                isLoading = uiState.isSubmitting,
            )
        }
    }
}

@Composable
private fun SectionLabel(text: String) {
    Text(text, style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.onSurfaceVariant)
    Spacer(Modifier.height(StevarisSpacing.xs))
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ChoiceField(label: String, value: String, options: List<String>, onSelect: (String) -> Unit) {
    var expanded by remember { mutableStateOf(false) }
    ExposedDropdownMenuBox(expanded = expanded, onExpandedChange = { expanded = it }, modifier = Modifier.fillMaxWidth()) {
        OutlinedTextField(
            value = value.replace('_', ' '),
            onValueChange = {},
            readOnly = true,
            label = { Text(label) },
            trailingIcon = { ExposedDropdownMenuDefaults.TrailingIcon(expanded) },
            modifier = Modifier.menuAnchor(MenuAnchorType.PrimaryNotEditable).fillMaxWidth(),
        )
        ExposedDropdownMenu(expanded = expanded, onDismissRequest = { expanded = false }) {
            options.forEach { option ->
                DropdownMenuItem(
                    text = { Text(option.replace('_', ' ')) },
                    onClick = {
                        onSelect(option)
                        expanded = false
                    },
                )
            }
        }
    }
}
