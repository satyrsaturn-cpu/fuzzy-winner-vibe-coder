$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$testMode = $env:MFI_WEATHER_WIDGET_TEST -eq '1'
trap {
    if (!$testMode) {
        [void][Windows.Forms.MessageBox]::Show(
            $_.Exception.Message, 'Погода — ошибка запуска',
            [Windows.Forms.MessageBoxButtons]::OK, [Windows.Forms.MessageBoxIcon]::Error)
    }
    break
}

$showSignal = $null
if (!$testMode) {
    $created = $false
    $showSignal = [Threading.EventWaitHandle]::new(
        $false, [Threading.EventResetMode]::AutoReset, 'Local\YekaterinburgWeatherWidget.Show', [ref]$created)
    if (!$created) {
        [void]$showSignal.Set()
        $showSignal.Dispose()
        return
    }
}
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

$forecastUrl = 'https://api.open-meteo.com/v1/forecast?latitude=56.8389&longitude=60.6057&current=temperature_2m,apparent_temperature,weather_code&daily=weather_code,temperature_2m_max,temperature_2m_min&timezone=Asia%2FYekaterinburg&forecast_days=7'
$background = [Drawing.Color]::FromArgb(19, 28, 44)
$card = [Drawing.Color]::FromArgb(28, 41, 61)
$white = [Drawing.Color]::FromArgb(241, 247, 255)
$muted = [Drawing.Color]::FromArgb(224, 236, 252)
$blue = [Drawing.Color]::FromArgb(178, 221, 255)
$locale = [Globalization.CultureInfo]::GetCultureInfo('ru-RU')

function Format-Temperature($Value) {
    if ($null -eq $Value) { return '—' }
    return ([Math]::Round([double]$Value, 0, [MidpointRounding]::AwayFromZero)).ToString('+0;-0;0') + '°'
}

function Get-WeatherName($Code) {
    if ($null -eq $Code) { return 'Нет данных' }
    switch ([int]$Code) {
        0 { 'Ясно' }
        1 { 'Малооблачно' }
        2 { 'Переменная облачность' }
        3 { 'Пасмурно' }
        { $_ -in 45, 48 } { 'Туман' }
        { $_ -in 51, 53, 55 } { 'Морось' }
        { $_ -in 56, 57, 66, 67 } { 'Ледяные осадки' }
        { $_ -in 61, 63, 65, 80, 81, 82 } { 'Дождь' }
        { $_ -in 71, 73, 75, 77, 85, 86 } { 'Снег' }
        { $_ -in 95, 96, 99 } { 'Гроза' }
        default { 'Нет данных' }
    }
}

if (-not ('WeatherOutlineLabel' -as [type])) {
    Add-Type -ReferencedAssemblies System.Windows.Forms, System.Drawing -TypeDefinition @"
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Runtime.InteropServices;
using System.Windows.Forms;

public static class WeatherTrayArtwork
{
    [DllImport("user32.dll")]
    private static extern bool DestroyIcon(IntPtr handle);

    private static void DrawSun(Graphics canvas, int x, int y, int radius)
    {
        using (var rays = new Pen(Color.FromArgb(255, 195, 86), 2f))
        using (var light = new SolidBrush(Color.FromArgb(255, 224, 118)))
        {
            rays.StartCap = rays.EndCap = LineCap.Round;
            for (int i = 0; i < 8; i++)
            {
                double angle = i * Math.PI / 4;
                float dx = (float)Math.Cos(angle);
                float dy = (float)Math.Sin(angle);
                canvas.DrawLine(rays, x + dx * (radius + 2), y + dy * (radius + 2),
                    x + dx * (radius + 4), y + dy * (radius + 4));
            }
            canvas.FillEllipse(light, x - radius, y - radius, radius * 2, radius * 2);
        }
    }

    private static void DrawCloud(Graphics canvas, int y)
    {
        using (var cloud = new SolidBrush(Color.FromArgb(224, 241, 255)))
        {
            canvas.FillEllipse(cloud, 5, y + 4, 12, 10);
            canvas.FillEllipse(cloud, 10, y, 13, 14);
            canvas.FillEllipse(cloud, 18, y + 5, 9, 9);
            canvas.FillRectangle(cloud, 10, y + 8, 12, 6);
        }
    }

    public static Icon Create(string weather)
    {
        using (var image = new Bitmap(32, 32, System.Drawing.Imaging.PixelFormat.Format32bppArgb))
        {
            using (var canvas = Graphics.FromImage(image))
            using (var border = new SolidBrush(Color.FromArgb(135, 170, 223)))
            using (var sky = new SolidBrush(Color.FromArgb(25, 43, 74)))
            using (var accent = new Pen(Color.FromArgb(114, 221, 255), 2.3f))
            using (var gold = new SolidBrush(Color.FromArgb(255, 220, 96)))
            {
                canvas.SmoothingMode = SmoothingMode.AntiAlias;
                accent.StartCap = accent.EndCap = LineCap.Round;
                canvas.FillEllipse(border, 0, 0, 32, 32);
                canvas.FillEllipse(sky, 1, 1, 30, 30);

                if (weather == "sun")
                {
                    DrawSun(canvas, 16, 16, 6);
                }
                else if (weather == "partly")
                {
                    DrawSun(canvas, 13, 12, 4);
                    canvas.TranslateTransform(3, 5);
                    canvas.ScaleTransform(0.85f, 0.85f);
                    DrawCloud(canvas, 10);
                }
                else if (weather == "cloud")
                {
                    DrawCloud(canvas, 9);
                }
                else
                {
                    DrawCloud(canvas, 6);
                    if (weather == "snow")
                    {
                        canvas.DrawLine(accent, 16, 21, 16, 28);
                        canvas.DrawLine(accent, 13, 23, 19, 26);
                        canvas.DrawLine(accent, 13, 26, 19, 23);
                    }
                    else if (weather == "storm")
                    {
                        canvas.FillPolygon(gold, new Point[] { new Point(16, 18), new Point(21, 18),
                            new Point(18, 22), new Point(22, 22), new Point(14, 29), new Point(16, 24), new Point(12, 24) });
                    }
                    else if (weather == "fog")
                    {
                        canvas.DrawLine(accent, 9, 23, 23, 23);
                        canvas.DrawLine(accent, 12, 27, 20, 27);
                    }
                    else
                    {
                        canvas.DrawLine(accent, 13, 22, 11, 26);
                        canvas.DrawLine(accent, 20, 22, 18, 26);
                    }
                }
            }

            IntPtr handle = image.GetHicon();
            try
            {
                using (var borrowed = Icon.FromHandle(handle))
                    return (Icon)borrowed.Clone();
            }
            finally
            {
                DestroyIcon(handle);
            }
        }
    }
}

public sealed class WeatherOutlineLabel : Label
{
    protected override void OnPaint(PaintEventArgs e)
    {
        if (String.IsNullOrEmpty(Text)) return;

        int scale = Math.Max(1, (int)Math.Round(e.Graphics.DpiX / 96f));
        Rectangle bounds = Rectangle.Inflate(ClientRectangle, -scale, -scale);
        TextFormatFlags flags = TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix |
            TextFormatFlags.PreserveGraphicsClipping | TextFormatFlags.NoPadding;
        if (TextAlign == ContentAlignment.TopRight) flags |= TextFormatFlags.Right;

        Color outline = Color.FromArgb(8, 14, 29);
        for (int y = -1; y <= 1; y++)
        {
            for (int x = -1; x <= 1; x++)
            {
                if (x == 0 && y == 0) continue;
                Rectangle offset = bounds;
                offset.Offset(x * scale, y * scale);
                TextRenderer.DrawText(e.Graphics, Text, Font, offset, outline, flags);
            }
        }
        TextRenderer.DrawText(e.Graphics, Text, Font, bounds, ForeColor, flags);
    }
}
"@
}

function New-Label($Text, $X, $Y, $Width, $Height, $FontSize, $Color, $Bold = $false) {
    $label = New-Object WeatherOutlineLabel
    $label.Text = $Text
    $label.Bounds = New-Object Drawing.Rectangle($X, $Y, $Width, $Height)
    $label.ForeColor = $Color
    $style = if ($Bold) { [Drawing.FontStyle]::Bold } else { [Drawing.FontStyle]::Regular }
    $label.Font = New-Object Drawing.Font('Segoe UI', $FontSize, $style)
    return $label
}

function New-Button($Text, $Name, $X) {
    $button = New-Object Windows.Forms.Button
    $button.Text = $Text
    $button.AccessibleName = $Name
    $button.Bounds = New-Object Drawing.Rectangle($X, 8, 24, 24)
    $button.UseVisualStyleBackColor = $false
    $button.BackColor = [Drawing.ColorTranslator]::FromHtml('#354054')
    $button.FlatAppearance.MouseOverBackColor = [Drawing.ColorTranslator]::FromHtml('#4C5971')
    $button.FlatAppearance.MouseDownBackColor = [Drawing.ColorTranslator]::FromHtml('#64708C')
    $button.ForeColor = [Drawing.Color]::White
    $button.FlatStyle = 'Flat'
    $button.FlatAppearance.BorderSize = 0
    $button.Cursor = [Windows.Forms.Cursors]::Hand
    $button.Font = New-Object Drawing.Font('Segoe MDL2 Assets', 9.75)
    return $button
}

$form = New-Object Windows.Forms.Form
$form.Text = 'Погода — Екатеринбург'
$form.FormBorderStyle = 'None'
$form.ClientSize = New-Object Drawing.Size(248, 272)
$form.BackColor = $background
$artworkPath = Join-Path $PSScriptRoot 'anime-background.png'
$artwork = $null
if (Test-Path -LiteralPath $artworkPath -PathType Leaf) {
    $sourceImage = [Drawing.Image]::FromFile($artworkPath)
    try {
        $artwork = [Drawing.Bitmap]::new($sourceImage)
    } finally {
        $sourceImage.Dispose()
    }
    $form.BackgroundImage = $artwork
    $form.BackgroundImageLayout = 'Stretch'
}
$form.StartPosition = 'Manual'
$form.ShowInTaskbar = $false
$form.AutoScaleMode = 'Dpi'
$area = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
$form.Location = New-Object Drawing.Point(($area.Right - $form.Width - 22), ($area.Bottom - $form.Height - 22))
$form.KeyPreview = $true

function Set-WidgetCorners {
    $width = $form.ClientSize.Width
    $height = $form.ClientSize.Height
    $diameter = [Math]::Min([Math]::Min($width, $height), [int][Math]::Round($width * 30 / 248))
    if ($diameter -lt 2) { return }

    $path = [Drawing.Drawing2D.GraphicsPath]::new()
    try {
        $path.AddArc(0, 0, $diameter, $diameter, 180, 90)
        $path.AddArc($width - $diameter, 0, $diameter, $diameter, 270, 90)
        $path.AddArc($width - $diameter, $height - $diameter, $diameter, $diameter, 0, 90)
        $path.AddArc(0, $height - $diameter, $diameter, $diameter, 90, 90)
        $path.CloseFigure()
        $previousRegion = $form.Region
        $form.Region = [Drawing.Region]::new($path)
        if ($previousRegion) { $previousRegion.Dispose() }
    } finally {
        $path.Dispose()
    }
}
$form.Add_ClientSizeChanged({ Set-WidgetCorners })
Set-WidgetCorners

$title = New-Label 'Екатеринбург' 11 8 148 23 11 $white $true
$title.Cursor = [Windows.Forms.Cursors]::SizeAll
$refreshButton = New-Button ([char]0xE72C) 'Обновить погоду' 162
$pinButton = New-Button ([char]0xE718) 'Поверх окон' 188
$closeButton = New-Button ([char]0xE711) 'Свернуть в трей' 214
$temperature = New-Label '—°' 10 31 228 39 26 $white $true
$conditions = New-Label 'Загружаем прогноз…' 12 72 224 23 10 $blue $true
$detail = New-Label '' 12 97 142 14 8 $muted $true
$heading = New-Label 'ПРОГНОЗ НА 7 ДНЕЙ' 12 113 224 14 8 $muted $true
$status = New-Label '' 12 252 224 16 8 $muted
foreach ($label in @($title, $temperature, $conditions, $detail, $heading, $status)) {
    $label.BackColor = [Drawing.Color]::Transparent
}
$form.Controls.AddRange(@($title, $refreshButton, $pinButton, $closeButton, $temperature, $conditions, $detail, $heading, $status))

$tooltips = New-Object Windows.Forms.ToolTip
$tooltips.SetToolTip($title, 'Потяните за заголовок, чтобы переместить виджет')
$tooltips.SetToolTip($refreshButton, 'Обновить погоду')
$tooltips.SetToolTip($pinButton, 'Закрепить поверх окон')
$tooltips.SetToolTip($closeButton, 'Свернуть в трей')

$rows = for ($index = 0; $index -lt 7; $index++) {
    $panel = New-Object Windows.Forms.Panel
    $panel.Bounds = New-Object Drawing.Rectangle(11, (127 + $index * 17), 226, 17)
    $panel.BackColor = [Drawing.Color]::Transparent
    $day = New-Label '' 1 0 56 17 9 $white $true
    $summary = New-Label '—' 58 0 88 17 8 $muted
    $range = New-Label '— / —' 147 0 79 17 9 $white $true
    foreach ($label in @($day, $summary, $range)) {
        $label.BackColor = [Drawing.Color]::Transparent
    }
    $range.TextAlign = 'TopRight'
    $panel.Controls.AddRange(@($day, $summary, $range))
    $form.Controls.Add($panel)
    [pscustomobject]@{ Day = $day; Summary = $summary; Range = $range }
}

$state = @{
    Client = $null; Task = $null; Started = [DateTime]::MinValue
    Updated = ''; DragStart = $null; WindowStart = $null
}

function Update-TrayIcon($Code) {
    $weather = if ($null -eq $Code) { 'partly' } else {
        switch ([int]$Code) {
            0 { 'sun' }
            { $_ -in 1, 2 } { 'partly' }
            3 { 'cloud' }
            { $_ -in 45, 48 } { 'fog' }
            { $_ -in 71, 73, 75, 77, 85, 86 } { 'snow' }
            { $_ -in 95, 96, 99 } { 'storm' }
            { $_ -in 51, 53, 55, 56, 57, 61, 63, 65, 66, 67, 80, 81, 82 } { 'rain' }
            default { 'partly' }
        }
    }
    if ($state.TrayWeather -eq $weather) { return }
    $art = [WeatherTrayArtwork]::Create($weather)
    $trayIcon.Icon = $art
    $state.TrayArtwork.Dispose()
    $state.TrayArtwork = $art
    $state.TrayWeather = $weather
}

$fadeTimer = [Windows.Forms.Timer]::new()
$fadeTimer.Interval = 16
$fadeClock = [Diagnostics.Stopwatch]::new()
$fadeState = @{ From = 1.0 }
function Start-WeatherFade([double]$From) {
    if (!$form.Visible -or ![Windows.Forms.SystemInformation]::IsMenuAnimationEnabled) { return }
    $fadeState.From = $From
    $form.Opacity = $From
    $fadeClock.Restart()
    $fadeTimer.Start()
}
$fadeTimer.Add_Tick({
    $fraction = [Math]::Min(1.0, $fadeClock.Elapsed.TotalMilliseconds / 210)
    $form.Opacity = $fadeState.From + (1 - $fadeState.From) * $fraction
    if ($fraction -ge 1) { $fadeTimer.Stop() }
})
$form.Add_VisibleChanged({ if ($form.Visible) { Start-WeatherFade 0.35 } })

function Update-Display($Forecast) {
    if ($Forecast.daily.time.Count -ne 7 -or $null -eq $Forecast.current.temperature_2m) {
        throw 'В ответе нет полного прогноза.'
    }
    Start-WeatherFade 0.78
    $temperature.Text = Format-Temperature $Forecast.current.temperature_2m
    $conditions.Text = Get-WeatherName $Forecast.current.weather_code
    Update-TrayIcon $Forecast.current.weather_code
    $detail.Text = 'Ощущается как ' + (Format-Temperature $Forecast.current.apparent_temperature)
    for ($index = 0; $index -lt 7; $index++) {
        $day = [DateTime]::ParseExact($Forecast.daily.time[$index], 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
        $rows[$index].Day.Text = if ($index -eq 0) { 'Сегодня' } else { $day.ToString('ddd d', $locale) }
        $weatherName = Get-WeatherName $Forecast.daily.weather_code[$index]
        $rows[$index].Summary.Text = switch ($weatherName) {
            'Переменная облачность' { 'Перем. обл.' }
            'Ледяные осадки' { 'Лед. осадки' }
            default { $weatherName }
        }
        $tooltips.SetToolTip($rows[$index].Summary, $weatherName)
        $high = Format-Temperature $Forecast.daily.temperature_2m_max[$index]
        $low = Format-Temperature $Forecast.daily.temperature_2m_min[$index]
        $rows[$index].Range.Text = "$high / $low"
    }
    $yekaterinburgTime = [TimeZoneInfo]::ConvertTimeBySystemTimeZoneId([DateTimeOffset]::UtcNow, 'Ekaterinburg Standard Time')
    $state.Updated = $yekaterinburgTime.ToString('HH:mm')
    $status.Text = 'Open-Meteo · обновлено в ' + $state.Updated
}

function Stop-Request {
    if ($null -ne $state.Client) {
        $state.Client.CancelAsync()
        $state.Client.Dispose()
    }
    $state.Client = $null
    $state.Task = $null
    $refreshButton.Enabled = $true
}

function Show-LoadError {
    if ($state.Updated) {
        $status.Text = 'Нет связи · данные на ' + $state.Updated
    } else {
        $conditions.Text = 'Не удалось загрузить погоду'
        $status.Text = 'Проверьте интернет или нажмите ↻'
    }
}

function Start-Refresh {
    if ($null -ne $state.Task) { return }
    $state.Started = [DateTime]::UtcNow
    $refreshButton.Enabled = $false
    try {
        $state.Client = New-Object Net.WebClient
        $state.Client.Encoding = [Text.Encoding]::UTF8
        $state.Task = $state.Client.DownloadStringTaskAsync([Uri]$forecastUrl)
        $status.Text = 'Обновление…'
    } catch {
        Stop-Request
        Show-LoadError
    }
}

$pollTimer = New-Object Windows.Forms.Timer
$pollTimer.Interval = 200
$pollTimer.Add_Tick({
    if ($null -eq $state.Task) { return }
    if ($state.Task.IsCompleted) {
        try {
            $payload = $state.Task.GetAwaiter().GetResult()
            Update-Display (ConvertFrom-Json -InputObject $payload)
        } catch {
            Show-LoadError
        } finally {
            Stop-Request
        }
    } elseif (([DateTime]::UtcNow - $state.Started).TotalSeconds -ge 15) {
        Stop-Request
        Show-LoadError
    }
})
$refreshTimer = New-Object Windows.Forms.Timer
$refreshTimer.Interval = 900000
$refreshTimer.Add_Tick({ Start-Refresh })

$title.Add_MouseDown({
    if ($_.Button -eq 'Left') {
        $state.DragStart = [Windows.Forms.Cursor]::Position
        $state.WindowStart = $form.Location
        $title.Capture = $true
    }
})
$title.Add_MouseMove({
    if ($null -ne $state.DragStart -and $title.Capture) {
        $position = [Windows.Forms.Cursor]::Position
        $form.Location = New-Object Drawing.Point(
            ($state.WindowStart.X + $position.X - $state.DragStart.X),
            ($state.WindowStart.Y + $position.Y - $state.DragStart.Y)
        )
    }
})
$title.Add_MouseUp({ $state.DragStart = $null; $title.Capture = $false })
$refreshButton.Add_Click({ Start-Refresh })
$pinButton.Add_Click({
    $form.TopMost = -not $form.TopMost
    $pinButton.BackColor = [Drawing.ColorTranslator]::FromHtml($(if ($form.TopMost) { '#555BA1' } else { '#354054' }))
    $pinButton.ForeColor = [Drawing.Color]::White
    $tooltips.SetToolTip($pinButton, $(if ($form.TopMost) { 'Открепить от верхнего слоя' } else { 'Закрепить поверх окон' }))
})
$trayMenu = New-Object Windows.Forms.ContextMenuStrip
$toggleItem = $trayMenu.Items.Add('Скрыть виджет')
$exitItem = $trayMenu.Items.Add('Выйти')
$trayIcon = New-Object Windows.Forms.NotifyIcon
$state.TrayWeather = 'partly'
$state.TrayArtwork = [WeatherTrayArtwork]::Create($state.TrayWeather)
$trayIcon.Icon = $state.TrayArtwork
$trayIcon.Text = $form.Text
$trayIcon.ContextMenuStrip = $trayMenu

function Show-Widget {
    $form.Show()
    $form.Activate()
}

function Switch-WidgetVisibility {
    if ($form.Visible) {
        $form.Hide()
    } else {
        Show-Widget
    }
}

$form.Add_VisibleChanged({
    $toggleItem.Text = if ($form.Visible) { 'Скрыть виджет' } else { 'Показать виджет' }
})
$toggleItem.Add_Click({ Switch-WidgetVisibility })
$trayIcon.Add_MouseClick({
    param($sender, $eventArgs)
    if ($eventArgs.Button -eq [Windows.Forms.MouseButtons]::Left) {
        Switch-WidgetVisibility
    }
})
$exitItem.Add_Click({ $form.Close() })
$closeButton.Add_Click({ $form.Hide() })
$form.Add_KeyDown({ if ($_.KeyCode -eq 'Escape') { $form.Hide() } })
$showTimer = New-Object Windows.Forms.Timer
$showTimer.Interval = 250
$showTimer.Add_Tick({
    if ($showSignal.WaitOne(0)) {
        Show-Widget
    }
})
$form.Add_Shown({
    $pollTimer.Start()
    $refreshTimer.Start()
    $showTimer.Start()
    Start-Refresh
})

try {
    if ($testMode) {
        $daily = @{ time = @(); weather_code = @(2, 67, 1, 45, 63, 95, 3); temperature_2m_max = @(-13, -11, -12, 2, 4, 5, 6); temperature_2m_min = @(-19, -15, -20, -3, -2, -1, 0) }
        for ($i = 0; $i -lt 7; $i++) { $daily.time += [DateTime]::Today.AddDays($i).ToString('yyyy-MM-dd') }
        Update-Display @{ current = @{ temperature_2m = -6.5; apparent_temperature = -10; weather_code = 2 }; daily = $daily }
        if ($temperature.Text -ne '-7°' -or $conditions.Text -ne 'Переменная облачность' -or $rows[6].Range.Text -ne '+6° / 0°') {
            throw 'Проверка отображения прогноза не прошла.'
        }
        Show-LoadError
        $expectedSummaries = @('Перем. обл.', 'Лед. осадки', 'Малооблачно')
        for ($i = 0; $i -lt 3; $i++) {
            if ($rows[$i].Summary.Text -ne $expectedSummaries[$i] -or $rows[$i].Range.Text -notmatch '^-\d+° / -\d+°$') {
                throw 'Проверка первых трёх строк прогноза не прошла.'
            }
        }
        $flags = [Windows.Forms.TextFormatFlags]'SingleLine, NoPadding, NoPrefix'
        $labels = @($conditions) + @($rows | ForEach-Object { $_.Day; $_.Summary; $_.Range })
        foreach ($label in $labels) {
            $size = [Windows.Forms.TextRenderer]::MeasureText($label.Text, $label.Font, [Drawing.Size]::Empty, $flags)
            if ($size.Width -gt ($label.ClientSize.Width - 2) -or $size.Height -gt ($label.ClientSize.Height - 2)) {
                throw "Текст не помещается: $($label.Text) ($size / $($label.ClientSize))."
            }
        }

        if ($status.Text -notlike 'Нет связи*' -or $temperature.Text -ne '-7°') { throw 'Проверка состояния без сети не прошла.' }
        $pinButton.PerformClick()
        if ($form.ShowInTaskbar -or $trayIcon.ContextMenuStrip.Items.Count -ne 2) {
            throw 'Проверка меню в трее не прошла.'
        }
        if ($form.Region.IsVisible(0, 0) -or !$form.Region.IsVisible(124, 136)) {
            throw 'Проверка скруглённых углов не прошла.'
        }
        $trayCases = @{ 0 = 'sun'; 2 = 'partly'; 3 = 'cloud'; 45 = 'fog'; 63 = 'rain'; 73 = 'snow'; 95 = 'storm' }
        foreach ($code in $trayCases.Keys) {
            Update-TrayIcon $code
            if ($state.TrayWeather -ne $trayCases[$code] -or $trayIcon.Icon.Width -ne 32) {
                throw 'Проверка значка погоды не прошла.'
            }
        }
        Write-Output 'Widget smoke test passed.'
    } else {
        $trayIcon.Visible = $true
        [Windows.Forms.Application]::Run($form)
    }
} finally {
    $fadeTimer.Dispose()
    $showTimer.Dispose()
    if ($showSignal) { $showSignal.Dispose() }
    $pollTimer.Dispose()
    $refreshTimer.Dispose()
    Stop-Request
    $trayIcon.Visible = $false
    $trayIcon.Dispose()
    $state.TrayArtwork.Dispose()
    $trayMenu.Dispose()
    $tooltips.Dispose()
    $form.Dispose()
    if ($artwork) { $artwork.Dispose() }
}


