type SearchParamValue = string | string[] | undefined;

const UUID_PATTERN = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export function getRequestedContributionTarget(searchParams: {
  person?: SearchParamValue;
  open?: SearchParamValue;
}): string | null {
  if (searchParams.open !== '1' || typeof searchParams.person !== 'string') {
    return null;
  }

  return UUID_PATTERN.test(searchParams.person) ? searchParams.person : null;
}
