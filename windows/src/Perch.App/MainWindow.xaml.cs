using System.Globalization;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Data;
using System.Windows.Input;
using Microsoft.Win32;
using Perch.Core.State;

namespace Perch.App;

public partial class MainWindow : Window
{
    private readonly MainViewModel _viewModel;

    public MainWindow()
    {
        InitializeComponent();
        _viewModel = new MainViewModel();
        DataContext = _viewModel;
        // Default to the secure-input token entry.
        _viewModel.UseSecureInput = true;
        TokenFileRadio.IsChecked = false;
        Closing += OnClosing;
    }

    private void TokenBox_PasswordChanged(object sender, RoutedEventArgs e)
    {
        // A PasswordBox cannot be data-bound (by design), so the SecureString is handed to
        // the view model directly and held only in memory for this connection.
        _viewModel.SecureToken = TokenBox.SecurePassword;
    }

    private void TokenFileRadio_Checked(object sender, RoutedEventArgs e)
    {
        if (_viewModel is not null) _viewModel.UseSecureInput = false;
    }

    private void BrowseToken_Click(object sender, RoutedEventArgs e)
    {
        var dialog = new OpenFileDialog
        {
            Title = "选择桥接令牌文件",
            CheckFileExists = true,
            Filter = "令牌或 JSON 文件 (*.token;*.json;*.txt)|*.token;*.json;*.txt|所有文件 (*.*)|*.*",
        };
        if (dialog.ShowDialog(this) == true)
        {
            _viewModel.UseSecureInput = false;
            _viewModel.TokenFilePath = dialog.FileName;
        }
    }

    private async void Connect_Click(object sender, RoutedEventArgs e) => await _viewModel.ConnectAsync();

    private async void Disconnect_Click(object sender, RoutedEventArgs e) => await _viewModel.DisconnectAsync();

    private async void Send_Click(object sender, RoutedEventArgs e)
    {
        await _viewModel.SendAsync();
        TranscriptScroll.ScrollToEnd();
    }

    private async void Cancel_Click(object sender, RoutedEventArgs e) => await _viewModel.CancelTurnAsync();

    /// Sends the composer text into the bridge's own next-turn queue instead of steering
    /// the live turn. The bridge persists it, so it goes out in order even after this
    /// client has exited.
    private async void SendQueued_Click(object sender, RoutedEventArgs e) => await _viewModel.SendQueuedAsync();

    private async void ResumeQueue_Click(object sender, RoutedEventArgs e) => await _viewModel.ResumeQueueAsync();

    private async void PauseQueue_Click(object sender, RoutedEventArgs e) => await _viewModel.PauseQueueAsync();

    /// Drops the one waiting message the reader clicked. Nothing else in the queue moves.
    private async void CancelQueued_Click(object sender, RoutedEventArgs e)
    {
        if (((FrameworkElement)sender).DataContext is QueuedRow row)
            await _viewModel.CancelQueuedAsync(row);
    }

    private async void DismissUncertain_Click(object sender, RoutedEventArgs e)
    {
        if (((FrameworkElement)sender).DataContext is QueuedRow row)
            await _viewModel.DismissUncertainAsync(row, () => MessageBox.Show(this,
                $"请先核对原会话。消息可能已送达。\n\n请求 ID {row.Id}\n\n" +
                "移除只会删除桥接队列里的这条记录，不会取消远端任务。若消息尚未送达，它将不会发出。其余消息仍暂停。\n\n确认移除吗？",
                "移除排队记录", MessageBoxButton.YesNo, MessageBoxImage.Warning, MessageBoxResult.No) == MessageBoxResult.Yes);
    }

    /// Reads one older page. The page is prepended above what the reader is looking at,
    /// so the scroll position moves down by exactly the height that was added and the
    /// message they were reading stays where it was.
    private async void LoadOlder_Click(object sender, RoutedEventArgs e)
    {
        var offset = TranscriptScroll.VerticalOffset;
        var extent = TranscriptScroll.ExtentHeight;
        if (!await _viewModel.LoadOlderAsync()) return;
        // Let the queued transcript rebuild run before measuring the new extent.
        await Dispatcher.InvokeAsync(() => { }, System.Windows.Threading.DispatcherPriority.Loaded);
        TranscriptScroll.UpdateLayout();
        var added = TranscriptScroll.ExtentHeight - extent;
        if (added > 0) TranscriptScroll.ScrollToVerticalOffset(offset + added);
    }

    // --- Pending approvals and questions: only these handlers submit a decision, and
    // each one carries the decision the reader clicked. Nothing answers on its own. ---

    private async void ApproveInteraction_Click(object sender, RoutedEventArgs e) =>
        await AnswerAsync(sender, row => row.Approve());

    private async void RejectInteraction_Click(object sender, RoutedEventArgs e) =>
        await AnswerAsync(sender, row => row.Reject());

    private async void CancelInteraction_Click(object sender, RoutedEventArgs e) =>
        await AnswerAsync(sender, row => row.Cancel());

    private async void SubmitText_Click(object sender, RoutedEventArgs e) =>
        await AnswerAsync(sender, row => row.SubmitText());

    private async void AnswerQuestions_Click(object sender, RoutedEventArgs e) =>
        await AnswerAsync(sender, row => row.Answer());

    private async void ApprovePlan_Click(object sender, RoutedEventArgs e) =>
        await AnswerAsync(sender, row => row.ApprovePlan());

    private async void RequestPlanChanges_Click(object sender, RoutedEventArgs e) =>
        await AnswerAsync(sender, row => row.RequestPlanChanges());

    private async void DeferPlan_Click(object sender, RoutedEventArgs e) =>
        await AnswerAsync(sender, row => row.DeferPlan());

    private async void ResumePlan_Click(object sender, RoutedEventArgs e) =>
        await AnswerAsync(sender, row => row.ResumePlan());

    private async Task AnswerAsync(object sender, Func<InteractionRow, InteractionReply> reply)
    {
        if (((FrameworkElement)sender).DataContext is InteractionRow row)
            await _viewModel.AnswerAsync(reply(row), row);
    }

    private async void Option_Click(object sender, RoutedEventArgs e)
    {
        if (((FrameworkElement)sender).DataContext is not InteractionOption option) return;
        // A question's option records the answer; a select request's option submits it.
        if (option.Question is { } question)
        {
            question.Answer = option.Label;
            return;
        }
        await _viewModel.AnswerAsync(option.Owner.Choose(option.Label), option.Owner);
    }

    private async void Composer_KeyDown(object sender, KeyEventArgs e)
    {
        // Enter sends, Shift+Enter inserts a newline.
        if (e.Key == Key.Enter && (Keyboard.Modifiers & ModifierKeys.Shift) == 0)
        {
            e.Handled = true;
            if (_viewModel.CanSend)
            {
                await _viewModel.SendAsync();
                TranscriptScroll.ScrollToEnd();
            }
        }
    }

    private async void OnClosing(object? sender, System.ComponentModel.CancelEventArgs e)
    {
        // Closing the window disconnects this client only; the remote bridge and any
        // running turn keep going.
        e.Cancel = true;
        await _viewModel.DisconnectAsync();
        Closing -= OnClosing;
        Close();
    }
}

/// Boolean → Visibility, inverted.
public sealed class InverseBooleanToVisibilityConverter : IValueConverter
{
    public object Convert(object value, Type targetType, object parameter, CultureInfo culture) =>
        value is true ? Visibility.Collapsed : Visibility.Visible;
    public object ConvertBack(object value, Type targetType, object parameter, CultureInfo culture) =>
        value is Visibility.Collapsed;
}

/// Boolean negation, for radio-button two-way binding against UseSecureInput.
public sealed class InverseBooleanConverter : IValueConverter
{
    public object Convert(object value, Type targetType, object parameter, CultureInfo culture) =>
        value is not true;
    public object ConvertBack(object value, Type targetType, object parameter, CultureInfo culture) =>
        value is not true;
}
