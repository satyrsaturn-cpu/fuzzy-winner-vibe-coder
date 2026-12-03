$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing, WindowsFormsIntegration, PresentationFramework, PresentationCore, WindowsBase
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

$cityFile = Join-Path $PSScriptRoot 'city.json'
$popularCities = @(
    [pscustomobject]@{name='Екатеринбург';latitude=56.8389;longitude=60.6057}
    [pscustomobject]@{name='Москва';latitude=55.7558;longitude=37.6173}
    [pscustomobject]@{name='Санкт-Петербург';latitude=59.9343;longitude=30.3351}
    [pscustomobject]@{name='Казань';latitude=55.7887;longitude=49.1221}
    [pscustomobject]@{name='Новосибирск';latitude=55.0287;longitude=82.9069}
)
$currentCity = $popularCities[0]
if (!$testMode -and [IO.File]::Exists($cityFile)) {
    try {
        $savedCity = [IO.File]::ReadAllText($cityFile) | ConvertFrom-Json
        if ($savedCity.name -and $null -ne $savedCity.latitude -and $null -ne $savedCity.longitude) { $currentCity = $savedCity }
    } catch { Write-Debug $_.Exception.Message }
}
function Get-ForecastUrl($city) {
    $coords = [string]::Format([Globalization.CultureInfo]::InvariantCulture,'latitude={0}&longitude={1}', $city.latitude, $city.longitude)
    "https://api.open-meteo.com/v1/forecast?${coords}&current=temperature_2m,apparent_temperature,weather_code&daily=weather_code,temperature_2m_max,temperature_2m_min&timezone=auto&forecast_days=7"
}
$background = [Drawing.Color]::FromArgb(32, 30, 39)
$card = [Drawing.Color]::FromArgb(50, 47, 58)
$white = [Drawing.Color]::FromArgb(241, 247, 255)
$muted = [Drawing.Color]::FromArgb(224, 236, 252)
$blue = [Drawing.Color]::FromArgb(229, 220, 240)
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

$availableFonts = [Drawing.FontFamily]::Families.Name
$textFont = if ($availableFonts -contains 'Segoe UI Variable Small') { 'Segoe UI Variable Small' } else { 'Segoe UI' }
$displayFont = if ($availableFonts -contains 'Segoe UI Variable Display') { 'Segoe UI Variable Display' } else { 'Segoe UI' }

function New-Label($Text, $X, $Y, $Width, $Height, $FontSize, $Color, $Bold = $false) {
    $label = New-Object WeatherOutlineLabel
    $label.Text = $Text
    $label.Bounds = New-Object Drawing.Rectangle($X, $Y, $Width, $Height)
    $label.ForeColor = $Color
    $style = if ($Bold) { [Drawing.FontStyle]::Bold } else { [Drawing.FontStyle]::Regular }
    $family = if ($FontSize -ge 11) { $displayFont } else { $textFont }
    $label.Font = New-Object Drawing.Font($family, $FontSize, $style)
    return $label
}

$form = New-Object Windows.Forms.Form
$form.Text = ('Погода — ' + $currentCity.name)
$form.FormBorderStyle = 'None'
$form.ClientSize = New-Object Drawing.Size(248, 254)
$form.BackColor = $background
$artworkPath = Join-Path $PSScriptRoot 'anime-background.png'
$artwork = [Drawing.Bitmap]::new(496, 508)
$graphics = [Drawing.Graphics]::FromImage($artwork)
try {
    $graphics.SmoothingMode = 'AntiAlias'
    $graphics.InterpolationMode = 'HighQualityBicubic'
    $graphics.ScaleTransform(2, 2)
    $windowBounds = [Drawing.Rectangle]::new(0, 0, 248, 254)
    $graphics.Clear([Drawing.Color]::FromArgb(24, 33, 54))
    if (Test-Path -LiteralPath $artworkPath -PathType Leaf) {
        $illustration = [Drawing.Image]::FromFile($artworkPath)
        try {
            $scale = [Math]::Max(248 / $illustration.Width, 254 / $illustration.Height)
            $width = $illustration.Width * $scale
            $height = $illustration.Height * $scale
            $graphics.DrawImage($illustration, [Drawing.RectangleF]::new(
                (248 - $width) / 2, (254 - $height) / 2, $width, $height))
        } finally { $illustration.Dispose() }
    }

    $shade = [Drawing.Color]::FromArgb(12, 19, 38)
    $veil = [Drawing.Drawing2D.LinearGradientBrush]::new($windowBounds,
        [Drawing.Color]::FromArgb(125, $shade), [Drawing.Color]::FromArgb(30, $shade), [Drawing.Drawing2D.LinearGradientMode]::Horizontal)
    $forecast = [Drawing.Rectangle]::new(7, 111, 234, 138)
    $glass = [Drawing.Drawing2D.LinearGradientBrush]::new($forecast,
        [Drawing.Color]::FromArgb(100, 63, 83, 119), [Drawing.Color]::FromArgb(165, 15, 25, 50), [Drawing.Drawing2D.LinearGradientMode]::Vertical)
    $edge = [Drawing.Pen]::new([Drawing.Color]::FromArgb(75, 221, 235, 255))
    $divider = [Drawing.Pen]::new([Drawing.Color]::FromArgb(47, 221, 235, 255))
    $path = [Drawing.Drawing2D.GraphicsPath]::new()
    try {
        $graphics.FillRectangle($veil, $windowBounds)
        $path.AddArc(7, 111, 22, 22, 180, 90)
        $path.AddArc(219, 111, 22, 22, 270, 90)
        $path.AddArc(219, 227, 22, 22, 0, 90)
        $path.AddArc(7, 227, 22, 22, 90, 90)
        $path.CloseFigure()
        $graphics.FillPath($glass, $path)
        $graphics.DrawPath($edge, $path)
        for ($i = 0; $i -lt 6; $i++) {
            $y = 133 + 19 * $i
            $graphics.DrawLine($divider, 14, $y, 234, $y)
        }
    } finally {
        $path.Dispose()
        $divider.Dispose()
        $edge.Dispose()
        $glass.Dispose()
        $veil.Dispose()
    }
} finally { $graphics.Dispose() }
$form.BackgroundImage = $artwork
$form.BackgroundImageLayout = 'Stretch'
$form.StartPosition = 'Manual'
$form.ShowInTaskbar = $false
$form.AutoScaleMode = 'Dpi'
$area = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
$form.Location = New-Object Drawing.Point(($area.Right - $form.Width - 22), ($area.Bottom - $form.Height - 22))
$form.KeyPreview = $true

function Set-WidgetCorners {
    $width = $form.ClientSize.Width
    $height = $form.ClientSize.Height
    $diameter = [Math]::Min([Math]::Min($width, $height), [int][Math]::Round($width * 40 / 248))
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

$title = New-Label ([string]$currentCity.name) 11 8 139 23 11 $white $true
$title.AutoEllipsis = $true
$title.Cursor = [Windows.Forms.Cursors]::SizeAll
$temperature = New-Label '—°' 11 28 227 43 29 $white
$conditions = New-Label 'Загружаем прогноз…' 12 71 224 21 10 $blue $true
$detail = New-Label '' 12 92 142 19 8 $muted $true
foreach ($label in @($title, $temperature, $conditions, $detail)) {
    $label.BackColor = [Drawing.Color]::Transparent
}
$toolbarMarkup = @"
<StackPanel xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
            xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
            Orientation="Horizontal" Background="Transparent" UseLayoutRounding="True">
    <StackPanel.Resources>
<Style x:Key="Tool" TargetType="{x:Type ButtonBase}" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml">
            <Setter Property="Width" Value="24"/><Setter Property="Height" Value="24"/>
            <Setter Property="Margin" Value="2,0,0,0"/>
            <Setter Property="FontFamily" Value="Segoe MDL2 Assets"/><Setter Property="FontSize" Value="13"/>
            <Setter Property="Foreground" Value="White"/><Setter Property="Background" Value="#66595967"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="{x:Type ButtonBase}">
              <Border CornerRadius="9" Background="{TemplateBinding Background}"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
            </ControlTemplate></Setter.Value></Setter>
            <Style.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter Property="Background" Value="#4C5971"/></Trigger>
              <Trigger Property="ToggleButton.IsChecked" Value="True"><Setter Property="Background" Value="#7560AD"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter Property="Background" Value="#64708C"/></Trigger>
            </Style.Triggers>
          </Style>
    </StackPanel.Resources>
    <Button Name="CityButton" Style="{StaticResource Tool}" Content="&#xE707;" ToolTip="Выбрать город" AutomationProperties.Name="Выбрать город"/>
    <Button Name="RefreshButton" Style="{StaticResource Tool}" Content="&#xE72C;" ToolTip="Обновить погоду" AutomationProperties.Name="Обновить погоду"/>
    <Button Name="CloseButton" Style="{StaticResource Tool}" Content="&#xE711;" ToolTip="Свернуть в трей" AutomationProperties.Name="Свернуть в трей"/>
</StackPanel>
"@
$toolbar = [Windows.Markup.XamlReader]::Parse($toolbarMarkup)
$cityButton = $toolbar.FindName('CityButton')
$refreshButton = $toolbar.FindName('RefreshButton')
$closeButton = $toolbar.FindName('CloseButton')
$toolbarHost = [Windows.Forms.Integration.ElementHost]::new()
$toolbarHost.Bounds = [Drawing.Rectangle]::new(158, 8, 78, 24)
$toolbarHost.BackColorTransparent = $true
$toolbarHost.Child = $toolbar

$form.Controls.AddRange(@($title, $toolbarHost, $temperature, $conditions, $detail))

$tooltips = New-Object Windows.Forms.ToolTip
$tooltips.SetToolTip($title, 'Потяните за заголовок, чтобы переместить виджет')

$rows = for ($index = 0; $index -lt 7; $index++) {
    $panel = New-Object Windows.Forms.Panel
    $panel.Bounds = New-Object Drawing.Rectangle(11, (115 + $index * 19), 226, 19)
    $panel.BackColor = [Drawing.Color]::Transparent
    $day = New-Label '' 1 0 61 19 8.5 $white $true
    $summary = New-Label '—' 62 0 85 19 8 $muted
    $range = New-Label '— / —' 147 0 79 19 8.5 $white $true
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
    $state.Updated = [DateTimeOffset]::UtcNow.ToOffset([TimeSpan]::FromSeconds([double]$Forecast.utc_offset_seconds)).ToString('HH:mm')
    $trayIcon.Text = $form.Text.Substring(0, [Math]::Min(63, $form.Text.Length))
}

function Stop-Request {
    if ($null -ne $state.Client) {
        $state.Client.CancelAsync()
        $state.Client.Dispose()
    }
    $state.Client = $null
    $state.Task = $null
    $refreshButton.IsEnabled = $true
}

function Show-LoadError {
    if ($state.Updated) {
        $trayIcon.Text = 'Нет связи · данные на ' + $state.Updated
    } else {
        $conditions.Text = 'Не удалось загрузить погоду'
        $trayIcon.Text = 'Погода · нет связи'
    }
}

function Start-Refresh {
    if ($null -ne $state.Task) { return }
    $state.Started = [DateTime]::UtcNow
    $refreshButton.IsEnabled = $false
    try {
        $state.Client = New-Object Net.WebClient
        $state.Client.Encoding = [Text.Encoding]::UTF8
        $state.Task = $state.Client.DownloadStringTaskAsync([Uri](Get-ForecastUrl $script:currentCity))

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
function Select-WeatherCity {
    $dialog = [Windows.Forms.Form]::new()
    $dialog.Text = 'Выбрать город'
    $dialog.StartPosition = 'CenterParent'
    $dialog.FormBorderStyle = 'FixedDialog'
    $dialog.MaximizeBox = $dialog.MinimizeBox = $false
    $dialog.ClientSize = [Drawing.Size]::new(360,270)
    $dialog.BackColor = $background
    $dialog.ForeColor = $white
    $query = [Windows.Forms.TextBox]::new()
    $query.SetBounds(12,14,245,26)
    $query.AccessibleName = 'Название города'
    $search = [Windows.Forms.Button]::new()
    $search.Text = 'Найти'
    $search.SetBounds(265,12,82,27)
    $list = [Windows.Forms.ListBox]::new()
    $list.SetBounds(12,50,335,150)
    $list.AccessibleName = 'Города'
    $matchesByIndex = [Collections.Generic.List[object]]::new()
    $message = [Windows.Forms.Label]::new()
    $message.SetBounds(12,200,335,28)
    $message.Text = 'Выберите из списка или введите название.'
    $apply = [Windows.Forms.Button]::new()
    $apply.Text = 'Выбрать'
    $apply.SetBounds(245,232,102,27)
    foreach ($button in @($apply,$search)) { $button.FlatStyle='Flat'; $button.BackColor=$card }
    $dialog.Controls.AddRange(@($query,$search,$list,$message,$apply))
    $dialog.AcceptButton = $search
    $lookup = @{Task=$null; Started=[datetime]::MinValue}
    $timer = [Windows.Forms.Timer]::new()
    $timer.Interval = 150
    $web = [Net.WebClient]::new()
    $web.Encoding = [Text.Encoding]::UTF8
    foreach ($city in $popularCities) {
        $matchesByIndex.Add($city)
        [void]$list.Items.Add([string]$city.name)
    }
    $list.SelectedIndex=0
    $search.Add_Click({
        $name = $query.Text.Trim()
        if ($name.Length -lt 2) { $message.Text='Введите хотя бы две буквы.'; return }
        $search.Enabled=$false
        $list.Items.Clear()
        $matchesByIndex.Clear()
        $message.Text='Поиск…'
        $lookup.Started=[datetime]::UtcNow
        $lookup.Task=$web.DownloadStringTaskAsync([Uri]('https://geocoding-api.open-meteo.com/v1/search?count=20&language=ru&name='+[Uri]::EscapeDataString($name)))
        $timer.Start()
    })
    $timer.Add_Tick({
        if (!$lookup.Task.IsCompleted) {
            if (([datetime]::UtcNow-$lookup.Started).TotalSeconds -gt 12) { $web.CancelAsync() }
            return
        }
        $timer.Stop()
        $search.Enabled=$true
        try {
            $data=$lookup.Task.GetAwaiter().GetResult() | ConvertFrom-Json
            foreach ($city in $data.results) {
                $label=(@($city.name,$city.admin1,$city.country) | Where-Object {$_}) -join ', '
                $matchesByIndex.Add($city)
                [void]$list.Items.Add($label)
            }
            if ($list.Items.Count) { $list.SelectedIndex=0; $message.Text='Выберите город.' }
            else { $message.Text='Совпадений нет. Уточните название.' }
        } catch { $message.Text='Поиск недоступен. Проверьте соединение.' }
    })
    $confirm = { if ($list.SelectedItem) { $dialog.DialogResult='OK' } }
    $apply.Add_Click($confirm)
    $list.Add_DoubleClick($confirm)
    try {
        if ($dialog.ShowDialog($form) -ne 'OK') { return }
        $city=$matchesByIndex[$list.SelectedIndex]
        $selection=[ordered]@{name=$city.name;latitude=$city.latitude;longitude=$city.longitude}
        [IO.File]::WriteAllText($cityFile,($selection | ConvertTo-Json -Compress))
        Stop-Request
        $script:currentCity=$selection
        $title.Text=$selection.name
        $form.Text='Погода — '+$selection.name
        $trayIcon.Text=$form.Text.Substring(0,[Math]::Min(63,$form.Text.Length))
        $state.Updated=''
        $temperature.Text='—°'
        $conditions.Text='Загружаем прогноз…'
        $detail.Text=''
        foreach ($row in $rows) { $row.Day.Text=''; $row.Summary.Text='—'; $row.Range.Text='— / —' }
        Start-Refresh
    } finally { $timer.Dispose(); $web.Dispose(); $dialog.Dispose() }
}
$cityButton.Add_Click({ Select-WeatherCity })
$refreshButton.Add_Click({ Start-Refresh })
$trayMenu = New-Object Windows.Forms.ContextMenuStrip
$toggleItem = $trayMenu.Items.Add('Скрыть виджет')
$pinItem = $trayMenu.Items.Add('Поверх всех окон')
$pinItem.CheckOnClick = $true
$pinItem.Checked = $form.TopMost
$pinItem.Add_CheckedChanged({ $form.TopMost = $pinItem.Checked })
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
    if ($testMode) { return }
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
        $labels = @($conditions, $detail) + @($rows | ForEach-Object { $_.Day; $_.Summary; $_.Range })
        foreach ($label in $labels) {
            $size = [Windows.Forms.TextRenderer]::MeasureText($label.Text, $label.Font, [Drawing.Size]::Empty, $flags)
            if ($size.Width -gt ($label.ClientSize.Width - 2) -or $size.Height -gt ($label.ClientSize.Height - 2)) {
                throw "Текст не помещается: $($label.Text) ($size / $($label.ClientSize))."
            }
        }

        if ($trayIcon.Text -notlike 'Нет связи*' -or $temperature.Text -ne '-7°') { throw 'Проверка состояния без сети не прошла.' }
        $initialPin = $form.TopMost
$pinItem.PerformClick()
if ($form.TopMost -eq $initialPin -or $pinItem.Checked -ne $form.TopMost) { throw 'Tray pin toggle failed' }
$pinItem.PerformClick()
if ($form.TopMost -ne $initialPin) { throw 'Tray pin restore failed' }
        if ($form.ShowInTaskbar -or $trayIcon.ContextMenuStrip.Items.Count -ne 3) {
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
        $form.Location = [Drawing.Point]::new(-10000, -10000)
        $form.Show()
        $form.Opacity = 1
        $toolbar.UpdateLayout()
        foreach ($button in @($cityButton, $refreshButton, $closeButton)) {
            [void]$button.ApplyTemplate()
            if ($button.Width -ne 24 -or $button.Style -ne $toolbar.Resources['Tool'] -or !$button.Template) {
                throw 'Шаблон кнопки из «Анекдота часа» не применился.'
            }
        }
        $image = [Windows.Media.Imaging.RenderTargetBitmap]::new(78, 24, 96, 96, [Windows.Media.PixelFormats]::Pbgra32)
        $image.Render($toolbar)
        [byte[]]$pixels = New-Object byte[] (78 * 24 * 4)
        $image.CopyPixels($pixels, 78 * 4, 0)
        for ($column = 0; $column -lt 3; $column++) {
            $brightPixels = 0
            for ($y = 4; $y -lt 20; $y++) {
                for ($x = $column * 26 + 5; $x -lt $column * 26 + 22; $x++) {
                    $offset = ($y * 78 + $x) * 4
                    if ($pixels[$offset] -gt 220 -and $pixels[$offset + 1] -gt 220 -and $pixels[$offset + 2] -gt 220) { $brightPixels++ }
                }
            }
            if ($brightPixels -lt 4) { throw "Значок кнопки не отрисовался: $column" }
        }

        $clickTest = @{ Refresh = $false }
        $refreshButton.Add_Click({ $clickTest.Refresh = $true })
        $state.Task = 'test'
        $refreshButton.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
        $state.Task = $null
        if (!$clickTest.Refresh) { throw 'Кнопка обновления не сработала' }
        $closeButton.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
        if ($form.Visible) { throw 'Кнопка сворачивания не сработала' }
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





