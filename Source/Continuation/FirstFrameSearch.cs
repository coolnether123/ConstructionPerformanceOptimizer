using System;
using System.Runtime.ExceptionServices;

namespace ConstructionPerformanceOptimizer.Continuation
{
    internal static class FirstFrameSearch
    {
        // The caller has proved vanilla starts with this candidate. On rejection, replay only
        // that first result. If the search sees the same frame again, let vanilla re-evaluate it.
        internal static bool AcceptOrReplay<T>(T frame, ref Predicate<T> validator) where T : class
        {
            Predicate<T> original = validator;
            ExceptionDispatchInfo failure = null;
            try
            {
                if (original(frame))
                {
                    return true;
                }
            }
            catch (Exception ex)
            {
                // Keep exception handling in the original region traversal.
                failure = ExceptionDispatchInfo.Capture(ex);
            }

            bool pending = true;
            validator = candidate =>
            {
                if (pending && ReferenceEquals(candidate, frame))
                {
                    pending = false;
                    failure?.Throw();
                    return false;
                }
                return original(candidate);
            };
            return false;
        }
    }
}
