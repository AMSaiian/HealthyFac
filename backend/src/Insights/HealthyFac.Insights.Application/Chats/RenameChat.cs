using FluentValidation;
using HealthyFac.Insights.Application.Chats.Turns;
using HealthyFac.Insights.Domain.Chats;
using HealthyFac.Shared.Application.CurrentUser;
using HealthyFac.Shared.Application.CurrentUser.Actors;
using HealthyFac.Shared.Application.ErrorHandling;
using HealthyFac.Shared.Application.TextInput;
using HealthyFac.Shared.Application.UseCases;
using HealthyFac.Shared.Application.UseCases.PreHandlerChecks;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Options;

namespace HealthyFac.Insights.Application.Chats;

public record RenameChatRequest : IRequest<ChatResponse>
{
    public required Guid CompanyId { get; init; }

    public required Guid ChatId { get; init; }

    public required string Title { get; init; }
}

public sealed class RenameChatRequestValidator : AbstractValidator<RenameChatRequest>
{
    public RenameChatRequestValidator()
    {
        RuleFor(request => request.CompanyId).NotEmpty().WithMessage(ChatErrors.CompanyIdRequired);
        RuleFor(request => request.ChatId).NotEmpty().WithMessage(ChatErrors.ChatIdRequired);

        RuleFor(request => request.Title)
            .NotEmpty()
            .WithMessage(ChatErrors.TitleRequired)
            .SingleLineText()
            .MaximumLength(Chat.TitleMaxLength)
            .WithMessage(ChatErrors.TitleTooLong);
    }
}

public sealed class RenameChatPreHandlerCheck(ICurrentUserProvider currentUser) : IPreHandlerCheck<RenameChatRequest>
{
    private readonly ICurrentUserProvider _currentUser = currentUser;

    public Task CheckAsync(RenameChatRequest request, CancellationToken cancellationToken)
    {
        _currentUser.GetActor().EnsureCompany(request.CompanyId);

        return Task.CompletedTask;
    }
}

/// <summary>
/// Renames a chat of the actor. A chat of another user and a deleted chat are "not found". A reply that still runs
/// (it streams for less than the turn limit) is <c>409</c> (<see cref="ChatErrors.TurnInProgress"/>); a dead reply
/// does not block the rename. A blocked chat renames too. A save that races another save of the chat fails with a
/// conflict (<see cref="ChatErrors.ChatRenameChanged"/>).
/// </summary>
/// <param name="dbContext">Loads and stores the chat.</param>
/// <param name="currentUser">Provides the user of the actor.</param>
/// <param name="timeProvider">Provides the time that decides whether a reply is dead.</param>
/// <param name="options">Holds the turn limit.</param>
public sealed class RenameChatRequestHandler(
    IInsightsDbContext dbContext,
    ICurrentUserProvider currentUser,
    TimeProvider timeProvider,
    IOptions<ChatTurnOptions> options
) : IRequestHandler<RenameChatRequest, ChatResponse>
{
    private readonly IInsightsDbContext _dbContext = dbContext;
    private readonly ICurrentUserProvider _currentUser = currentUser;
    private readonly TimeProvider _timeProvider = timeProvider;
    private readonly ChatTurnOptions _options = options.Value;

    public async Task<ChatResponse> HandleAsync(
        RenameChatRequest request,
        CancellationToken cancellationToken = default(CancellationToken)
    )
    {
        var ownerId = _currentUser.GetUserId();

        var chat = await _dbContext.Chats
                .Include(candidate => candidate.Messages)
                .SingleOrDefaultAsync(
                    candidate => candidate.Id == request.ChatId
                        && candidate.OwnerUserId == ownerId
                        && candidate.CompanyId == request.CompanyId,
                    cancellationToken)
            ?? throw new NotFoundException(ChatErrors.ChatNotFound);

        var now = _timeProvider.GetUtcNow().UtcDateTime;
        var limit = TimeSpan.FromSeconds(_options.TurnLimitSeconds);

        if (chat.Messages.Any(message => message.IsStreaming && !message.IsDead(now, limit)))
        {
            throw new ConflictException(ChatErrors.TurnInProgress);
        }

        chat.Rename(request.Title);

        try
        {
            await _dbContext.SaveChangesAsync(cancellationToken);
        }
        catch (DbUpdateConcurrencyException exception)
        {
            throw new ConflictException(ChatErrors.ChatRenameChanged, exception);
        }

        return chat.ToResponse();
    }
}
