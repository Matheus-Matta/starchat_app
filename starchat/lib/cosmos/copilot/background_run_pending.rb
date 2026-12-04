# Raised from a tool call that started a background run, so the parent run stops without recording a tool result.
class Cosmos::Copilot::BackgroundRunPending < StandardError
end
